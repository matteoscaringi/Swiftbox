import CoreML

/// Reads an `MLMultiArray` (Float32 or Float16, any strides) by index, for the
/// stem model's outputs.
struct MultiArrayReader {
    let array: MLMultiArray
    /// How far apart, in elements, neighbours along each dimension are.
    let strides: [Int]
    /// The array holds Float16 values (otherwise Float32).
    let isHalfPrecision: Bool

    /// A reader for `array`.
    init(_ array: MLMultiArray) {
        self.array = array
        strides = array.strides.map(\.intValue)
        isHalfPrecision = array.dataType == .float16
    }

    /// The element at [first, second, third, fourth] of a 4-dimensional array.
    @inline(__always)
    func value(_ first: Int, _ second: Int, _ third: Int, _ fourth: Int) -> Float {
        element(at: first * strides[0] + second * strides[1] + third * strides[2] + fourth * strides[3])
    }

    /// The element at [first, second, third] of a 3-dimensional array.
    @inline(__always)
    func value(_ first: Int, _ second: Int, _ third: Int) -> Float {
        element(at: first * strides[0] + second * strides[1] + third * strides[2])
    }

    /// The element `offset` elements from the start of the array's memory.
    @inline(__always)
    private func element(at offset: Int) -> Float {
        if isHalfPrecision {
            return Float(array.dataPointer.assumingMemoryBound(to: Float16.self)[offset])
        }
        return array.dataPointer.assumingMemoryBound(to: Float.self)[offset]
    }
}
