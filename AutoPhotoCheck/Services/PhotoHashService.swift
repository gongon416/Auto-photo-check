import Foundation
import CryptoKit
import CoreGraphics
import ImageIO

enum PhotoHashService {

    static func computeFingerprint(from data: Data, pixelWidth: Int, pixelHeight: Int) -> PhotoFingerprint {
        let digest = SHA256.hash(data: data)
        let sha256 = digest.map { String(format: "%02x", $0) }.joined()

        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = createOrientedThumbnail(from: source, maxPixelSize: 64) else {
            let ratio = (pixelWidth > 0 && pixelHeight > 0) ? Double(pixelWidth) / Double(pixelHeight) : 1.0
            return PhotoFingerprint(
                sha256: sha256,
                dataSize: data.count,
                hasPerceptual: false,
                dHash: 0,
                aHash: 0,
                avgR: 0,
                avgG: 0,
                avgB: 0,
                aspectRatio: ratio
            )
        }

        let w = cgImage.width
        let h = cgImage.height
        let ratio = (h > 0) ? Double(w) / Double(h) : 1.0

        let dHash = computeDHash(cgImage: cgImage)
        let (aHash, avgR, avgG, avgB) = computeAHashAndColor(cgImage: cgImage)

        return PhotoFingerprint(
            sha256: sha256,
            dataSize: data.count,
            hasPerceptual: true,
            dHash: dHash,
            aHash: aHash,
            avgR: avgR,
            avgG: avgG,
            avgB: avgB,
            aspectRatio: ratio
        )
    }

    private static func createOrientedThumbnail(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func renderRGBA(cgImage: CGImage, width: Int, height: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    private static func computeDHash(cgImage: CGImage) -> UInt64 {
        guard let pixels = renderRGBA(cgImage: cgImage, width: 9, height: 8) else { return 0 }
        var hash: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 {
                let i1 = (y * 9 + x) * 4
                let i2 = (y * 9 + x + 1) * 4
                let g1 = 0.299 * Double(pixels[i1]) + 0.587 * Double(pixels[i1 + 1]) + 0.114 * Double(pixels[i1 + 2])
                let g2 = 0.299 * Double(pixels[i2]) + 0.587 * Double(pixels[i2 + 1]) + 0.114 * Double(pixels[i2 + 2])
                hash <<= 1
                if g1 > g2 {
                    hash |= 1
                }
            }
        }
        return hash
    }

    private static func computeAHashAndColor(cgImage: CGImage) -> (UInt64, Double, Double, Double) {
        guard let pixels = renderRGBA(cgImage: cgImage, width: 8, height: 8) else {
            return (0, 0, 0, 0)
        }
        var luminances = [Double](repeating: 0, count: 64)
        var sumL: Double = 0
        var sumR: Double = 0
        var sumG: Double = 0
        var sumB: Double = 0

        for i in 0..<64 {
            let o = i * 4
            let r = Double(pixels[o])
            let g = Double(pixels[o + 1])
            let b = Double(pixels[o + 2])
            let l = 0.299 * r + 0.587 * g + 0.114 * b
            luminances[i] = l
            sumL += l
            sumR += r
            sumG += g
            sumB += b
        }

        let mean = sumL / 64.0
        var hash: UInt64 = 0
        for i in 0..<64 {
            hash <<= 1
            if luminances[i] >= mean {
                hash |= 1
            }
        }

        return (hash, sumR / 64.0, sumG / 64.0, sumB / 64.0)
    }

    static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }

    static func colorDistance(_ a: PhotoFingerprint, _ b: PhotoFingerprint) -> Double {
        let dr = a.avgR - b.avgR
        let dg = a.avgG - b.avgG
        let db = a.avgB - b.avgB
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    static func areDuplicates(_ a: PhotoFingerprint, _ b: PhotoFingerprint, tolerance: Int) -> Bool {
        if !a.sha256.isEmpty && a.sha256 == b.sha256 {
            return true
        }
        guard a.hasPerceptual && b.hasPerceptual else {
            return false
        }

        let maxRatio = max(a.aspectRatio, b.aspectRatio, 0.0001)
        let ratioDiff = abs(a.aspectRatio - b.aspectRatio) / maxRatio
        if ratioDiff > (0.04 + Double(tolerance) * 0.015) {
            return false
        }

        let cDist = colorDistance(a, b)
        let dDist = hammingDistance(a.dHash, b.dHash)
        let aDist = hammingDistance(a.aHash, b.aHash)

        if tolerance == 0 {
            return dDist == 0 && aDist == 0 && cDist <= 6.0
        }

        if cDist > (14.0 + Double(tolerance) * 5.5) {
            return false
        }
        if dDist <= tolerance && aDist <= tolerance + 2 {
            return true
        }
        if dDist <= tolerance + 1 && Double(dDist + aDist) <= Double(tolerance) * 1.65 {
            return true
        }
        return false
    }

    static func groupDuplicates(photos: [ScannedPhoto], tolerance: Int) -> [DuplicateGroup] {
        let n = photos.count
        guard n >= 2 else { return [] }

        var parent = Array(0..<n)

        func find(_ x: Int) -> Int {
            var cur = x
            while parent[cur] != cur {
                parent[cur] = parent[parent[cur]]
                cur = parent[cur]
            }
            return cur
        }

        func union(_ a: Int, _ b: Int) {
            let ra = find(a)
            let rb = find(b)
            if ra != rb {
                parent[rb] = ra
            }
        }

        // Exact SHA-256 pass in O(n)
        var byHash: [String: Int] = [:]
        for i in 0..<n {
            let h = photos[i].fingerprint.sha256
            if let existing = byHash[h] {
                union(existing, i)
            } else {
                byHash[h] = i
            }
        }

        // Perceptual hash pairwise pass
        for i in 0..<n {
            guard photos[i].fingerprint.hasPerceptual else { continue }
            for j in (i + 1)..<n {
                guard photos[j].fingerprint.hasPerceptual else { continue }
                if find(i) == find(j) { continue }
                if areDuplicates(photos[i].fingerprint, photos[j].fingerprint, tolerance: tolerance) {
                    union(i, j)
                }
            }
        }

        var buckets: [Int: [ScannedPhoto]] = [:]
        for i in 0..<n {
            let root = find(i)
            buckets[root, default: []].append(photos[i])
        }

        var rawGroups: [(isExact: Bool, items: [ScannedPhoto])] = []
        for members in buckets.values where members.count >= 2 {
            let sorted = members.sorted { lhs, rhs in
                let areaL = lhs.item.pixelWidth * lhs.item.pixelHeight
                let areaR = rhs.item.pixelWidth * rhs.item.pixelHeight
                if areaL != areaR { return areaL > areaR }
                if lhs.fingerprint.dataSize != rhs.fingerprint.dataSize {
                    return lhs.fingerprint.dataSize > rhs.fingerprint.dataSize
                }
                let dateL = lhs.item.creationDate ?? .distantFuture
                let dateR = rhs.item.creationDate ?? .distantFuture
                if dateL != dateR { return dateL < dateR }
                return lhs.id < rhs.id
            }

            let firstHash = sorted[0].fingerprint.sha256
            let isExact = sorted.allSatisfy { $0.fingerprint.sha256 == firstHash }
            rawGroups.append((isExact: isExact, items: sorted))
        }

        rawGroups.sort { lhs, rhs in
            if lhs.isExact != rhs.isExact { return lhs.isExact && !rhs.isExact }
            if lhs.items.count != rhs.items.count { return lhs.items.count > rhs.items.count }
            return (lhs.items.first?.id ?? "") < (rhs.items.first?.id ?? "")
        }

        return rawGroups.enumerated().map { idx, group in
            let items = group.items.enumerated().map { memberIdx, photo in
                DuplicateGroupItem(
                    id: photo.id,
                    photo: photo,
                    role: memberIdx == 0 ? .keep : .delete
                )
            }
            let gid = items.map(\.id).joined(separator: "_")
            return DuplicateGroup(id: gid, index: idx + 1, isExact: group.isExact, items: items)
        }
    }
}
