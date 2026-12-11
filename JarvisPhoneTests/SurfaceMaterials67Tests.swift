import XCTest
import SceneKit
import UIKit
@testable import JarvisPhone

final class SurfaceMaterials67Tests: XCTestCase {
    func testVoiceRequiresExplicitMaterialIntentAndRejectsNegation() {
        XCTAssertEqual(SurfaceMaterialCommand67.parse("Jarvis, parede de metal"), .search("metal", .wall))
        XCTAssertEqual(SurfaceMaterialCommand67.parse("piso de pedra"), .search("pedra", .floor))
        XCTAssertEqual(SurfaceMaterialCommand67.parse("material madeira"), .search("madeira", nil))
        XCTAssertEqual(SurfaceMaterialCommand67.parse("buscar material mármore"), .search("marmore", nil))
        XCTAssertEqual(SurfaceMaterialCommand67.parse("aplicar material 1"), .apply(1))
        XCTAssertEqual(SurfaceMaterialCommand67.parse("aplicar material três"), .apply(3))
        XCTAssertEqual(SurfaceMaterialCommand67.parse("remover material do piso"), .remove(.floor))
        XCTAssertNil(SurfaceMaterialCommand67.parse("não aplicar material 1"))
        XCTAssertNil(SurfaceMaterialCommand67.parse("não buscar material pedra"))
        XCTAssertNil(SurfaceMaterialCommand67.parse("aplicar material 7"))
        XCTAssertNil(SurfaceMaterialCommand67.parse("a parede de metal está velha"))
        XCTAssertNil(SurfaceMaterialCommand67.parse("madeira"))
        XCTAssertEqual(SurfaceMaterialCommand67.parse("fechar materiais"),.close)
    }

    func testCurrentCatalogMetadataAndMillimetres() throws {
        let data = Data(#"{"wood_deck":{"name":"Wood Deck","type":1,"dimensions":[1800,900],"category":"Wood/Boards","tags":["floor"],"download_count":100},"a_model":{"name":"Chair","type":2},"../bad":{"name":"Bad","type":1}}"#.utf8)
        let items = try SurfaceMaterialAsset67.decodeCatalog(data)
        XCTAssertEqual(items.count, 1)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.tileSizeMetres.x, 1.8, accuracy: 0.0001)
        XCTAssertEqual(item.tileSizeMetres.y, 0.9, accuracy: 0.0001)
        XCTAssertEqual(item.sourceURL.absoluteString, "https://polyhaven.com/a/wood_deck")
        XCTAssertEqual(SurfaceMaterialAsset67.search(items, query: "madeira").map(\.id), ["wood_deck"])
        XCTAssertTrue(SurfaceMaterialAsset67.search(items, query: "pedra").isEmpty)
    }

    func testCatalogCapsResultsAndKeepsSearchLocalAndDeterministic() {
        let assets = (1...10).map { index in
            SurfaceMaterialAsset67(id: "stone_\(index)", name: "Stone \(index)", tags: ["floor"], dimensions: [], downloads: index)
        }
        XCTAssertEqual(SurfaceMaterialAsset67.search(assets, query: "pedra").count, 6)
        XCTAssertEqual(SurfaceMaterialAsset67.search(assets, query: "pedra").first?.id, "stone_10")
        XCTAssertTrue(SurfaceMaterialAsset67.search(assets, query: "de da uma").isEmpty)
        XCTAssertEqual(assets[0].tileSizeMetres, SIMD2(repeating: 1))
    }

    func testFileDecoderChooses1KColorOpenGLAndRoughnessOnly() throws {
        let data = Data(#"{"Diffuse":{"2k":{"jpg":{"url":"https://dl.polyhaven.org/2k.jpg","size":100}},"1k":{"jpg":{"url":"https://dl.polyhaven.org/color.jpg","size":100}}},"nor_gl":{"1k":{"png":{"url":"https://dl.polyhaven.org/gl.png","size":200}}},"nor_dx":{"1k":{"jpg":{"url":"https://dl.polyhaven.org/dx.jpg","size":100}}},"Rough":{"1k":{"jpg":{"url":"https://dl.polyhaven.org/rough.jpg","size":100}}},"Displacement":{"1k":{"png":{"url":"https://dl.polyhaven.org/disp.png","size":100}}}}"#.utf8)
        let files = try SurfaceMaterialFiles67.decode(data)
        XCTAssertEqual(files.diffuse.url.lastPathComponent, "color.jpg")
        XCTAssertEqual(files.normal?.url.lastPathComponent, "gl.png")
        XCTAssertEqual(files.roughness?.url.lastPathComponent, "rough.jpg")
        XCTAssertNil(files.metalness)
    }

    func testDirectXNormalIsNotSilentlyLoadedAndHigherResolutionIsNotFallback() throws {
        let dxOnly = Data(#"{"Diffuse":{"1k":{"jpg":{"url":"https://dl.polyhaven.org/color.jpg","size":100}}},"nor_dx":{"1k":{"jpg":{"url":"https://dl.polyhaven.org/dx.jpg","size":100}}}}"#.utf8)
        XCTAssertNil(try SurfaceMaterialFiles67.decode(dxOnly).normal)
        let high = Data(#"{"Diffuse":{"2k":{"jpg":{"url":"https://dl.polyhaven.org/color.jpg","size":100}}}}"#.utf8)
        XCTAssertThrowsError(try SurfaceMaterialFiles67.decode(high))
        let oversized = Data(#"{"Diffuse":{"1k":{"jpg":{"url":"https://dl.polyhaven.org/color.jpg","size":99999999}}}}"#.utf8)
        XCTAssertThrowsError(try SurfaceMaterialFiles67.decode(oversized))
    }

    func testDownloadURLsAreHTTPSAndPolyHavenOnly() throws {
        for value in ["http://dl.polyhaven.org/a.jpg", "https://dl.polyhaven.org.evil.test/a.jpg", "https://evil.test/a.jpg", "https://user:secret@dl.polyhaven.org/a.jpg", "file:///tmp/a.jpg", "https://dl.polyhaven.org:8080/a.jpg"] {
            XCTAssertFalse(SurfaceMaterialFiles67.allowed(try XCTUnwrap(URL(string: value))))
        }
        XCTAssertTrue(SurfaceMaterialFiles67.allowed(try XCTUnwrap(URL(string: "https://dl.polyhaven.org/file/ph-assets/test.jpg"))))
        XCTAssertTrue(SurfaceMaterialFiles67.allowed(try XCTUnwrap(URL(string: "https://api.polyhaven.com/assets?type=textures")), api: true))
        let untrusted = Data(#"{"Diffuse":{"1k":{"jpg":{"url":"https://evil.test/color.jpg","size":100}}}}"#.utf8)
        XCTAssertThrowsError(try SurfaceMaterialFiles67.decode(untrusted))
    }

    @MainActor func testMetricTilingPreservesCutoutElementsAndDoesNotAddGeometry() throws {
        let asset = SurfaceMaterialAsset67(id: "stone", name: "Stone", tags: [], dimensions: [2000,1000], downloads: 1)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let ready = SurfaceMaterialReady67(asset: asset, diffuse: image, normal: nil, roughness: nil, metalness: nil)
        let positions = SCNGeometrySource(vertices: [SCNVector3(0,0,0), SCNVector3(4,0,0), SCNVector3(0,0,3)])
        let element = SCNGeometryElement(indices: [Int32(0),1,2], primitiveType: .triangles)
        let node = SCNNode(geometry: SCNGeometry(sources: [positions], elements: [element]))
        XCTAssertTrue(ready.apply(to: node, mapping: .floorXZ))
        let geometry = try XCTUnwrap(node.geometry)
        XCTAssertEqual(geometry.elements.count, 1)
        XCTAssertEqual(geometry.elements[0].data, element.data)
        XCTAssertEqual(geometry.elements[0].primitiveCount, 1)
        XCTAssertEqual(geometry.sources(for: .vertex).first?.vectorCount, 3)
        XCTAssertEqual(geometry.firstMaterial?.diffuse.contentsTransform.m11 ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(geometry.firstMaterial?.diffuse.contentsTransform.m22 ?? 0, 1, accuracy: 0.0001)
        XCTAssertFalse(geometry.firstMaterial?.displacement.contents is UIImage)
        XCTAssertEqual(SurfaceMaterialReady67.tileSize(asset.tileSizeMetres, override: 0.001), SIMD2(repeating: 0.05))
        XCTAssertEqual(SurfaceMaterialReady67.tileSize(asset.tileSizeMetres, override: .infinity), asset.tileSizeMetres)
    }
}
