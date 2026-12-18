"""Convert Meta's HT-Demucs (MIT) to a Core ML model for Swiftbox stems.

The STFT / iSTFT and the mean/std normalisation stay outside the model:
Core ML has no complex tensors, and the large reductions overflow fp16 on the
Neural Engine. Swiftbox does them with Accelerate. For one 7.8 s segment the
model takes the *normalised* inputs
  mix  : (1, 2, L)          stereo waveform, 44.1 kHz, (x - mean) / std
  spec : (1, 4, 2048, T)    STFT of the padded mix as real/imag channels, normalised
and returns normalised outputs of both branches:
  spec_out : (1, 16, 2048, T)   4 sources x (2 channels x real/imag)
  wave_out : (1, 8, L)          4 sources x 2 channels
Swiftbox de-normalises them with the same mean/std, then
stem = iSTFT(spec_out) + wave_out.

Usage (tested with torch 2.5.1, demucs 4.0.1, coremltools 8.3.0, einops):
  python convert_htdemucs.py <output dir>

Accuracy against PyTorch, 30 s of a house track (stem SNR):
  GPU, fp16 weights   53-63 dB   <- what Swiftbox uses
  Neural Engine       ~0-8 dB    fp16 accumulation breaks HT-Demucs' GroupNorm layers
"""
import os
import sys
import torch
import coremltools as ct
from einops import rearrange
from demucs.pretrained import get_model


class SafeNorm(torch.nn.Module):
    """GroupNorm / LayerNorm written so they stay accurate in fp16 on the Neural Engine.

    Core ML's fused norms lose precision on the ANE for near-silent frequency bins
    (variance much smaller than the mean) and can overflow on loud ones. This
    version rescales by the max magnitude (norms are scale invariant) and uses a
    two-pass variance, mean((x - mean)^2).
    """

    def __init__(self, norm):
        super().__init__()
        self.norm = norm

    def forward(self, x):
        n = self.norm
        if isinstance(n, torch.nn.LayerNorm):
            k = len(n.normalized_shape)
            dims = tuple(range(x.dim() - k, x.dim()))
            x = x / x.abs().amax(dim=dims, keepdim=True).clamp(min=1e-4)
            mu = x.mean(dim=dims, keepdim=True)
            d = x - mu
            var = (d * d).mean(dim=dims, keepdim=True)
            y = d * torch.rsqrt(var + n.eps)
            if n.elementwise_affine:
                y = y * n.weight + n.bias
            return y
        # GroupNorm over (B, C, *): channels are dim 1.
        if type(n).__name__ == "MyGroupNorm":     # demucs transformer: (B, T, C) input
            x = x.transpose(1, 2)
            return self._group(x).transpose(1, 2)
        return self._group(x)

    def _group(self, x):
        n = self.norm
        shape = x.shape
        g = n.num_groups
        xg = x.reshape(shape[0], g, -1)
        xg = xg / xg.abs().amax(dim=2, keepdim=True).clamp(min=1e-4)
        mu = xg.mean(dim=2, keepdim=True)
        d = xg - mu
        var = (d * d).mean(dim=2, keepdim=True)
        y = (d * torch.rsqrt(var + n.eps)).reshape(shape)
        if n.affine:
            extra = [1] * (len(shape) - 2)
            y = y * n.weight.view(1, -1, *extra) + n.bias.view(1, -1, *extra)
        return y


class ScaledConv(torch.nn.Module):
    """conv(x) computed as conv'(x * k) / k with bias' = bias * k.

    Identical maths, but keeps tiny high-frequency inputs and their products out
    of fp16's subnormal range, which the Neural Engine flushes to zero.
    """

    def __init__(self, conv, k=128.0):
        super().__init__()
        self.conv = conv
        self.k = k
        if conv.bias is not None:
            conv.bias.data = conv.bias.data * k

    def forward(self, x):
        return self.conv(x * self.k) / self.k


def make_ane_safe_input(model):
    model.encoder[0].conv = ScaledConv(model.encoder[0].conv)
    model.tencoder[0].conv = ScaledConv(model.tencoder[0].conv)


def make_ane_safe(module):
    for name, child in module.named_children():
        if isinstance(child, (torch.nn.GroupNorm, torch.nn.LayerNorm)):
            setattr(module, name, SafeNorm(child))
        else:
            make_ane_safe(child)


class Core(torch.nn.Module):
    def __init__(self, m):
        super().__init__()
        self.m = m

    def forward(self, mix, mag):
        m = self.m
        x = mag      # already normalised by the caller
        xt = mix     # already normalised by the caller

        saved, saved_t, lengths, lengths_t = [], [], [], []
        for idx, encode in enumerate(m.encoder):
            lengths.append(x.shape[-1])
            inject = None
            if idx < len(m.tencoder):
                lengths_t.append(xt.shape[-1])
                tenc = m.tencoder[idx]
                xt = tenc(xt)
                if not tenc.empty:
                    saved_t.append(xt)
                else:
                    inject = xt
            x = encode(x, inject)
            if idx == 0 and m.freq_emb is not None:
                frs = torch.arange(x.shape[-2], device=x.device)
                emb = m.freq_emb(frs).t()[None, :, :, None].expand_as(x)
                x = x + m.freq_emb_scale * emb
            saved.append(x)

        if m.crosstransformer:
            if m.bottom_channels:
                b, c, f, t = x.shape
                x = rearrange(x, "b c f t-> b c (f t)")
                x = m.channel_upsampler(x)
                x = rearrange(x, "b c (f t)-> b c f t", f=f)
                xt = m.channel_upsampler_t(xt)
            x, xt = m.crosstransformer(x, xt)
            if m.bottom_channels:
                x = rearrange(x, "b c f t-> b c (f t)")
                x = m.channel_downsampler(x)
                x = rearrange(x, "b c (f t)-> b c f t", f=f)
                xt = m.channel_downsampler_t(xt)

        for idx, decode in enumerate(m.decoder):
            skip = saved.pop(-1)
            x, pre = decode(x, skip, lengths.pop(-1))
            offset = m.depth - len(m.tdecoder)
            if idx >= offset:
                tdec = m.tdecoder[idx - offset]
                length_t = lengths_t.pop(-1)
                if tdec.empty:
                    pre = pre[:, :, 0]
                    xt, _ = tdec(pre, None, length_t)
                else:
                    skip = saved_t.pop(-1)
                    xt, _ = tdec(xt, skip, length_t)

        return x, xt   # (1, S*4, Fq, T), (1, S*2, L), still normalised


def main(out_dir):
    # The fused attention fast path has no Core ML equivalent; use the plain ops.
    torch.backends.mha.set_fastpath_enabled(False)
    bag = get_model("htdemucs")
    model = bag.models[0].eval()
    for p in model.parameters():
        p.requires_grad_(False)
    if os.environ.get("SWIFTBOX_SAFE_NORMS") == "1":
        make_ane_safe(model)
    make_ane_safe_input(model)
    sr = model.samplerate
    L = int(model.segment * sr)
    T = -(-L // model.hop_length)
    print("sources", model.sources, "segment samples", L, "frames", T)

    core = Core(model).eval()
    mix = torch.randn(1, 2, L)
    mag = torch.randn(1, 4, model.nfft // 2, T)
    with torch.no_grad():
        traced = torch.jit.trace(core, (mix, mag), check_trace=False)

    mlmodel = ct.convert(
        traced,
        inputs=[ct.TensorType(name="mix", shape=mix.shape), ct.TensorType(name="spec", shape=mag.shape)],
        outputs=[ct.TensorType(name="spec_out"), ct.TensorType(name="wave_out")],
        compute_precision=ct.precision.FLOAT16,
        compute_units=ct.ComputeUnit.ALL,
        minimum_deployment_target=ct.target.macOS15,
    )
    # Optional 8-bit weights (~60 MB). Off by default: it costs ~30 dB of accuracy
    # on the bass stem compared with the fp16 weights.
    if os.environ.get("SWIFTBOX_QUANTIZE") == "1":
        config = ct.optimize.coreml.OptimizationConfig(
            global_config=ct.optimize.coreml.OpLinearQuantizerConfig(
                mode="linear_symmetric", granularity="per_block", block_size=32))
        mlmodel = ct.optimize.coreml.linear_quantize_weights(mlmodel, config)
    mlmodel.short_description = "HT-Demucs 4-stem separation (drums, bass, other, vocals). Meta AI, MIT licence."
    mlmodel.user_defined_metadata["sources"] = ",".join(model.sources)
    mlmodel.user_defined_metadata["segment_samples"] = str(L)
    mlmodel.user_defined_metadata["frames"] = str(T)
    mlmodel.save(f"{out_dir}/HTDemucs.mlpackage")
    print("saved")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
