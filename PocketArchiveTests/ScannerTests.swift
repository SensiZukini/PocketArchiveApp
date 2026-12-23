import XCTest
import CoreGraphics
@testable import PocketArchive

/// Pieces of the scanner that need no model files.
final class ScannerGeometryTests: XCTestCase {
    func testHomographyMapsCorners() {
        let src = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 20), CGPoint(x: 0, y: 20)]
        let dst = [CGPoint(x: 5, y: 7), CGPoint(x: 31, y: 2), CGPoint(x: 40, y: 50), CGPoint(x: 1, y: 44)]
        let h = ScanGeometry.homography(from: src, to: dst)
        for (s, d) in zip(src, dst) {
            let w = h[6] * s.x + h[7] * s.y + h[8]
            XCTAssertEqual((h[0] * s.x + h[1] * s.y + h[2]) / w, d.x, accuracy: 1e-9)
            XCTAssertEqual((h[3] * s.x + h[4] * s.y + h[5]) / w, d.y, accuracy: 1e-9)
        }
    }

    func testResizeWeightsAreNormalisedAndKeepAFlatImageFlat() {
        for (lo, w) in ScanGeometry.aaWeights(input: 536, output: 312) {
            XCTAssertGreaterThanOrEqual(lo, 0)
            XCTAssertEqual(w.reduce(0, +), 1, accuracy: 1e-5)
        }
        let flat = [Float](repeating: 100, count: 384 * 536 * 3)
        let r = ScanGeometry.resize(flat, w: 384, h: 536, to: 224, 312)
        XCTAssertEqual(r.count, 224 * 312 * 3)
        XCTAssertEqual(r.min()!, 100, accuracy: 1e-3); XCTAssertEqual(r.max()!, 100, accuracy: 1e-3)
    }

    func testPortraitTurnsStartOnAShortEdge() {
        // a landscape-lying card: wide in x, corners given in a scrambled order
        let quad = [CGPoint(x: 400, y: 300), CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 0), CGPoint(x: 0, y: 300)]
        let turns = ScanGeometry.portraitTurns(quad)
        XCTAssertEqual(turns.count, 2)
        for t in turns {
            let e0 = hypot(t[1].x - t[0].x, t[1].y - t[0].y), e1 = hypot(t[2].x - t[1].x, t[2].y - t[1].y)
            XCTAssertLessThanOrEqual(e0, e1)
        }
        XCTAssertEqual(turns[0][0], turns[1][2])   // the half turn
    }

    func testWarpOfAnAxisAlignedQuadCopiesPixels() {
        // a 4x4 photo; warping its full extent to 4x4 reproduces it exactly
        let px = (0..<48).map { UInt8($0 * 5) }
        let img = RGBImage(width: 4, height: 4, pixels: px)
        let q = [CGPoint(x: 0, y: 0), CGPoint(x: 4, y: 0), CGPoint(x: 4, y: 4), CGPoint(x: 0, y: 4)]
        let out = ScanGeometry.warp(img, quad: q, w: 4, h: 4)
        for i in 0..<48 { XCTAssertEqual(out[i], Float(px[i]), accuracy: 1e-3) }
    }

    func testIndexSearchRanksAndKeepsOneEntryPerCard() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("scan-index-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // rows: e0 (card a), e0 (card a, second picture), e1 (card b), 0.5*e0 (card c); float16 bits
        func row(_ first: UInt16, _ second: UInt16) -> [UInt16] { var r = [UInt16](repeating: 0, count: 512); r[0] = first; r[1] = second; return r }
        let rows = row(0x3C00, 0) + row(0x3C00, 0) + row(0, 0x3C00) + row(0x3800, 0)
        try rows.withUnsafeBytes { Data($0) }.write(to: dir.appendingPathComponent("index.f16"))
        try "english/s/a\nenglish/s/a\njapanese/s/b\nenglish/s/c".write(to: dir.appendingPathComponent("prints.txt"), atomically: true, encoding: .utf8)
        let index = try ScanIndex(folder: dir)
        var q = [Float](repeating: 0, count: 512); q[0] = 1
        let r = index.search(q)
        XCTAssertEqual(r.map(\.cardID), ["english/s/a", "english/s/c", "japanese/s/b"])
        XCTAssertEqual(r[0].similarity, 1, accuracy: 1e-6)
        XCTAssertEqual(r[1].similarity, 0.5, accuracy: 1e-6)
    }
}

/// The Swift scanner against the numpy reference (pipeline/scanner_ref.py) on the same synthetic photos. Runs in the
/// CI scanner-parity job, which builds the scanner files from the pinned Hugging Face release and the photos from the
/// committed sample list (pipeline/scanner_baseline.json); skipped elsewhere.
final class ScannerParityTests: XCTestCase {
    func testSwiftMatchesNumpyReference() throws {
        let env = ProcessInfo.processInfo.environment
        guard let fx = env["SCANNER_FIXTURES"], let pack = env["SCANNER_PACK"] else {
            throw XCTSkip("Needs TEST_RUNNER_SCANNER_FIXTURES and TEST_RUNNER_SCANNER_PACK (CI scanner-parity job).")
        }
        let scanner = try CardScanner(folder: URL(fileURLWithPath: pack))
        let root = URL(fileURLWithPath: fx)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("expected.json"))) as? [String: Any])
        let results = try XCTUnwrap(json["results"] as? [[String: Any]])
        XCTAssertFalse(results.isEmpty)

        var n = 0, sameTop1 = 0, sameTurn = 0, sameTop5 = 0
        var diffs: [Float] = []
        var pos = 0, refTop1 = 0, swiftTop1 = 0, visionFound = 0, visionTop1 = 0, visionTop3 = 0
        var neg = 0, visionNegAccepted = 0, quadErr: [Double] = []
        var scanMs: [Double] = []   // one known-quad scan (both turns), to track the matcher's speed between builds
        for r in results {
            let file = try XCTUnwrap(r["file"] as? String)
            guard let cg = RGBImage.cgImage(contentsOf: root.appendingPathComponent(file)), let img = RGBImage(cgImage: cg) else {
                XCTFail("could not decode \(file)"); continue
            }
            let quad = try XCTUnwrap(r["quad"] as? [[NSNumber]]).map { CGPoint(x: $0[0].doubleValue, y: $0[1].doubleValue) }
            let top = try XCTUnwrap(r["top"] as? [[Any]])
            let ref = top.map { ($0[0] as? String ?? "", ($0[1] as? NSNumber)?.floatValue ?? 0) }
            let truth = r["truth"] as? String

            let started = Date()
            let res = scanner.scan(img, quad: quad)
            scanMs.append(Date().timeIntervalSince(started) * 1000)
            n += 1
            if res.candidates.first?.cardID == ref[0].0 { sameTop1 += 1 }
            if res.candidates.prefix(5).map(\.cardID) == ref.prefix(5).map(\.0) { sameTop5 += 1 }
            if res.turn == (r["turn"] as? NSNumber)?.intValue { sameTurn += 1 }
            diffs.append(abs((res.candidates.first?.similarity ?? 0) - ref[0].1))

            // End to end: Vision finds the quad.
            let det = CardScanner.detectQuad(cg)
            let v = det.map { scanner.scan(img, quad: $0) }
            if let det {
                // mean corner distance to the true quad, corners matched as a set
                quadErr.append(det.map { p in quad.map { hypot(Double($0.x - p.x), Double($0.y - p.y)) }.min()! }.reduce(0, +) / 4)
            }
            if let truth {
                pos += 1
                if ref[0].0 == truth { refTop1 += 1 }
                if res.isMatch && res.candidates.first?.cardID == truth { swiftTop1 += 1 }
                if let v {
                    visionFound += 1
                    if v.isMatch && v.candidates.first?.cardID == truth { visionTop1 += 1 }
                    if v.candidates.prefix(3).contains(where: { $0.cardID == truth }) { visionTop3 += 1 }
                }
            } else {
                neg += 1
                if v?.isMatch == true { visionNegAccepted += 1 }
            }
        }
        diffs.sort()
        quadErr.sort()
        scanMs.sort()
        let summary: [String: Any] = [
            "samples": n, "same_top1_as_reference": sameTop1, "same_top5_as_reference": sameTop5, "same_turn": sameTurn,
            "top1_sim_abs_diff_median": diffs[diffs.count / 2], "top1_sim_abs_diff_max": diffs.last ?? 0,
            "positives": pos, "reference_top1": refTop1, "swift_known_quad_top1": swiftTop1,
            "vision_found_card": visionFound, "vision_top1": visionTop1, "vision_top3": visionTop3,
            "vision_quad_corner_err_px_median": quadErr.isEmpty ? -1 : quadErr[quadErr.count / 2],
            "negatives": neg, "vision_negatives_above_floor": visionNegAccepted,
            "scan_ms_median": Int(scanMs[scanMs.count / 2]), "scan_ms_max": Int(scanMs.last ?? 0),
        ]
        let line = String(data: try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys]), encoding: .utf8)!
        print("SCANNER_PARITY " + line)
        let att = XCTAttachment(string: line); att.name = "scanner-parity.json"; att.lifetime = .keepAlways; add(att)

        // The port must agree with the reference: identical twins (reprints sharing one picture) may swap on float noise.
        XCTAssertGreaterThanOrEqual(Double(sameTop1) / Double(n), 0.97, line)
        XCTAssertLessThan(diffs[diffs.count / 2], 0.002, line)
        XCTAssertLessThan(diffs.last ?? 1, 0.02, line)
    }
}
