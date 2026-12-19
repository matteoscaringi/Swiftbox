import AudioToolbox
import CoreAudio

/// Makes the AUHAL output unit that plays to an audio device.
enum OutputUnit {
    /// Makes the output unit for `device`: its buffer size, a float
    /// non-interleaved stream with all its output channels, and the render
    /// callback, which gets `context`. Returns the unit (not yet initialized or
    /// started) and the channel count.
    static func make(
        for device: AudioDevice,
        bufferFrames: UInt32,
        maximumFrames: UInt32,
        renderCallback: AURenderCallback,
        context: UnsafeMutableRawPointer,
    ) throws -> (AudioUnit, channels: Int) {
        let audioUnit = try newHALUnit()
        var deviceID = device.id
        try setProperty(
            kAudioOutputUnitProperty_CurrentDevice,
            of: audioUnit,
            scope: kAudioUnitScope_Global,
            to: &deviceID,
            "Choosing the audio device",
        )
        AudioDevices.setBufferSize(device.id, frames: min(bufferFrames, maximumFrames))
        // The render can't take more than `maximumFrames` at a time.
        var maximumSlice = maximumFrames
        try setProperty(
            kAudioUnitProperty_MaximumFramesPerSlice,
            of: audioUnit,
            scope: kAudioUnitScope_Global,
            to: &maximumSlice,
            "Setting the audio buffer limit",
        )

        let channels = max(2, device.outputChannels)
        var format = streamFormat(channels: channels, sampleRate: device.sampleRate)
        try setProperty(
            kAudioUnitProperty_StreamFormat,
            of: audioUnit,
            scope: kAudioUnitScope_Input,
            to: &format,
            "Setting the audio format",
        )

        var callback = AURenderCallbackStruct(inputProc: renderCallback, inputProcRefCon: context)
        try setProperty(
            kAudioUnitProperty_SetRenderCallback,
            of: audioUnit,
            scope: kAudioUnitScope_Input,
            to: &callback,
            "Connecting the audio output",
        )
        return (audioUnit, channels)
    }

    /// A new instance of Apple's HAL output unit, not yet set up.
    private static func newHALUnit() throws -> AudioUnit {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0,
        )
        // The HAL output unit is part of macOS, so these only fail on a broken system;
        // -1 stands in for the status Core Audio doesn't give.
        guard let component = AudioComponentFindNext(nil, &description) else {
            throw SystemStatusError(operation: "Finding the audio output unit", status: -1)
        }
        var newUnit: AudioUnit?
        try SystemStatusError.check(
            AudioComponentInstanceNew(component, &newUnit),
            "Opening the audio output unit",
        )
        guard let audioUnit = newUnit else {
            throw SystemStatusError(operation: "Opening the audio output unit", status: -1)
        }
        return audioUnit
    }

    /// The stream the render callback fills: 32-bit floats, one buffer per channel.
    private static func streamFormat(channels: Int, sampleRate: Double) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4,  // one 32-bit float per channel buffer
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 32,
            mReserved: 0,
        )
    }

    /// Sets one of the unit's properties (on element 0). Throws, naming
    /// `operation`, if Core Audio refuses.
    private static func setProperty<Value>(
        _ property: AudioUnitPropertyID,
        of audioUnit: AudioUnit,
        scope: AudioUnitScope,
        to value: inout Value,
        _ operation: String,
    ) throws {
        let status = withUnsafeBytes(of: &value) { bytes in
            AudioUnitSetProperty(audioUnit, property, scope, 0, bytes.baseAddress, UInt32(bytes.count))
        }
        try SystemStatusError.check(status, operation)
    }
}
