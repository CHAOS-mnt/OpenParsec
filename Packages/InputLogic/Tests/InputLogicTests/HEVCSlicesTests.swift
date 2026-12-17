import CHEVCSlices
import Testing

// First NAL byte = type << 1: 0x26 = IDR slice (19), 0x02 = P slice (1), 0x40 = VPS (32), 0x4e = SEI (39).
// The top bit of a slice's third byte marks the first slice of a picture.
struct HEVCSlicesTests {
	private func collect(_ data: [UInt8]) -> (bytes: [UInt8], count: Int32) {
		var count: Int32 = 0
		let size = hevc_collect_slices(data, data.count, nil, &count)
		var out = [UInt8](repeating: 0xEE, count: size + 1)
		var second: Int32 = 0
		let written = hevc_collect_slices(data, data.count, &out, &second)
		#expect(written == size)
		#expect(second == count)
		#expect(out.last == 0xEE)
		return (Array(out.dropLast()), count)
	}

	@Test func nothingLeft() {
		let result = collect([])
		#expect(result.count == 0)
		#expect(result.bytes == [])
	}

	@Test func secondSliceWithEitherStartCode() {
		for code: [UInt8] in [[0, 0, 1], [0, 0, 0, 1]] {
			let result = collect(code + [0x26, 1, 0x7F, 0x80])
			#expect(result.count == 1)
			#expect(result.bytes == [0, 0, 0, 4, 0x26, 1, 0x7F, 0x80])
		}
	}

	@Test func severalSlicesAndTrailingZeros() {
		let result = collect([0, 0, 0, 1, 0x02, 1, 0x2A, 0, 0, 1, 0x02, 1, 0x3B, 0xCC, 0, 0, 0])
		#expect(result.count == 2)
		#expect(result.bytes == [0, 0, 0, 3, 0x02, 1, 0x2A, 0, 0, 0, 4, 0x02, 1, 0x3B, 0xCC])
	}

	@Test func skipsWhatIsNotASlice() {
		let result = collect([0, 0, 1, 0x4E, 1, 0x05, 0, 0, 1, 0x40, 1, 0x0C, 0, 0, 1, 0x02, 1, 0x5D])
		#expect(result.count == 1)
		#expect(result.bytes == [0, 0, 0, 3, 0x02, 1, 0x5D])
	}

	@Test func stopsAtTheNextPicture() {
		let result = collect([0, 0, 1, 0x02, 1, 0x2A, 0, 0, 1, 0x02, 1, 0xAA, 0, 0, 1, 0x02, 1, 0x3B])
		#expect(result.count == 1)
		#expect(result.bytes == [0, 0, 0, 3, 0x02, 1, 0x2A])
	}

	@Test func keepsEmulationPreventionBytes() {
		let result = collect([0, 0, 1, 0x02, 1, 0, 0, 3, 1, 0x80])
		#expect(result.bytes == [0, 0, 0, 7, 0x02, 1, 0, 0, 3, 1, 0x80])
	}

	@Test func ignoresACutOffStartCode() {
		#expect(collect([0, 0, 1]).count == 0)
		#expect(collect([0, 0, 1, 0x02]).count == 0)
		#expect(collect([0xFF, 0, 0]).count == 0)
	}
}
