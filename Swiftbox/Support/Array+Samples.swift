import Accelerate

/// Adding samples into part of a sample array, with Accelerate, as the stem
/// separator's overlap-add does.
extension Array where Element == Float {
    /// Adds the first `count` of `values` to this array's elements from `offset` on.
    mutating func add(_ values: [Float], count: Int, at offset: Int) {
        precondition(offset >= 0 && offset + count <= self.count && count <= values.count)
        withUnsafeMutableBufferPointer { elements in
            guard let first = elements.baseAddress else { return }  // empty: nothing to add to
            vDSP_vadd(first + offset, 1, values, 1, first + offset, 1, vDSP_Length(count))
        }
    }

    /// Adds `count` of `values`, from `valuesOffset` on, each times the weight
    /// at the same place in `weights`, to this array's elements from `offset` on.
    mutating func add(
        _ values: [Float],
        from valuesOffset: Int,
        times weights: [Float],
        count: Int,
        at offset: Int,
    ) {
        precondition(offset >= 0 && offset + count <= self.count && count <= weights.count)
        precondition(valuesOffset >= 0 && valuesOffset + count <= values.count)
        values.withUnsafeBufferPointer { source in
            withUnsafeMutableBufferPointer { elements in
                // Both are non-empty (the preconditions), unless `count` is 0.
                guard let firstValue = source.baseAddress, let first = elements.baseAddress else { return }
                vDSP_vma(
                    firstValue + valuesOffset,
                    1,
                    weights,
                    1,
                    first + offset,
                    1,
                    first + offset,
                    1,
                    vDSP_Length(count),
                )
            }
        }
    }
}
