import Foundation
import SceneKit
import UIKit

/// Zero-dependency glTF 2.0 binary (.glb) loader targeting SceneKit for elantra_n.glb.
enum GLBSceneLoader {
    enum LoadError: LocalizedError {
        case invalidHeader
        case missingChunks
        case decodeFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidHeader: return "The car model header could not be read"
            case .missingChunks: return "The car model is missing geometry data"
            case .decodeFailed(let msg): return "The car model could not be read: \(msg)"
            }
        }
    }

    private struct GLTFDocument: Decodable {
        struct SceneObj: Decodable { let nodes: [Int]? }
        struct Node: Decodable {
            let name: String?
            let mesh: Int?
            let children: [Int]?
            let matrix: [Float]?
            let translation: [Float]?
            let rotation: [Float]?
            let scale: [Float]?
        }
        struct Mesh: Decodable {
            let name: String?
            let primitives: [Primitive]
        }
        struct Primitive: Decodable {
            let attributes: [String: Int]
            let indices: Int?
            let material: Int?
        }
        struct Accessor: Decodable {
            let bufferView: Int?
            let byteOffset: Int?
            let componentType: Int
            let count: Int
            let type: String
        }
        struct BufferView: Decodable {
            let buffer: Int
            let byteOffset: Int?
            let byteLength: Int
            let byteStride: Int?
        }
        struct Material: Decodable {
            struct PBR: Decodable {
                let baseColorFactor: [Float]?
                let baseColorTexture: TextureInfo?
                let metallicFactor: Float?
                let roughnessFactor: Float?
                let metallicRoughnessTexture: TextureInfo?
            }
            struct TextureInfo: Decodable {
                let index: Int
            }
            let name: String?
            let pbrMetallicRoughness: PBR?
            let normalTexture: TextureInfo?
            let emissiveTexture: TextureInfo?
            let emissiveFactor: [Float]?
            let alphaMode: String?
            let doubleSided: Bool?
        }
        struct Texture: Decodable {
            let source: Int?
        }
        struct Image: Decodable {
            let bufferView: Int?
            let mimeType: String?
        }

        let scene: Int?
        let scenes: [SceneObj]?
        let nodes: [Node]?
        let meshes: [Mesh]?
        let accessors: [Accessor]?
        let bufferViews: [BufferView]?
        let materials: [Material]?
        let textures: [Texture]?
        let images: [Image]?
    }

    static func loadScene(named resourceName: String, extension ext: String = "glb") throws -> SCNScene {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: ext) else {
            throw LoadError.decodeFailed("Missing \(resourceName).\(ext) in bundle")
        }
        let data = try Data(contentsOf: url)
        return try loadScene(from: data)
    }

    static func loadScene(from data: Data) throws -> SCNScene {
        guard data.count >= 20 else { throw LoadError.invalidHeader }
        let magic = data.readUInt32LE(at: 0)
        let version = data.readUInt32LE(at: 4)
        guard magic == 0x46546C67, version == 2 else { throw LoadError.invalidHeader }

        var offset = 12
        var jsonData: Data?
        var binData: Data?

        while offset + 8 <= data.count {
            let chunkLen = Int(data.readUInt32LE(at: offset))
            let chunkType = data.readUInt32LE(at: offset + 4)
            let chunkStart = offset + 8
            let chunkEnd = min(data.count, chunkStart + chunkLen)
            let chunk = data.subdata(in: chunkStart..<chunkEnd)
            if chunkType == 0x4E4F534A { // JSON
                jsonData = chunk
            } else if chunkType == 0x004E4942 { // BIN
                binData = chunk
            }
            offset = chunkStart + chunkLen
        }

        guard let jData = jsonData, let bData = binData else {
            throw LoadError.missingChunks
        }

        let doc = try JSONDecoder().decode(GLTFDocument.self, from: jData)
        let loadedImages = loadImages(doc: doc, bin: bData)
        let scnMaterials = buildMaterials(doc: doc, images: loadedImages)
        let meshGeometries = buildMeshGeometries(doc: doc, bin: bData, materials: scnMaterials)

        let scene = SCNScene()
        let rootIdx = doc.scene ?? 0
        let rootNodeIndices = doc.scenes?[safe: rootIdx]?.nodes ?? Array(0..<(doc.nodes?.count ?? 0))

        for idx in rootNodeIndices {
            if let child = buildNode(index: idx, doc: doc, meshGeometries: meshGeometries) {
                scene.rootNode.addChildNode(child)
            }
        }
        return scene
    }

    private static func loadImages(doc: GLTFDocument, bin: Data) -> [UIImage?] {
        guard let images = doc.images, let views = doc.bufferViews else { return [] }
        return images.map { img in
            guard let bvIdx = img.bufferView, let bv = views[safe: bvIdx] else { return nil }
            let start = bv.byteOffset ?? 0
            let end = min(bin.count, start + bv.byteLength)
            guard start < end else { return nil }
            let sub = bin.subdata(in: start..<end)
            return UIImage(data: sub)
        }
    }

    private static func textureImage(index: Int?, doc: GLTFDocument, images: [UIImage?]) -> UIImage? {
        guard let idx = index,
              let tex = doc.textures?[safe: idx],
              let src = tex.source,
              let img = images[safe: src] else { return nil }
        return img
    }

    private static func buildMaterials(doc: GLTFDocument, images: [UIImage?]) -> [SCNMaterial] {
        guard let mats = doc.materials else { return [] }
        return mats.map { m in
            let mat = SCNMaterial()
            mat.name = m.name
            mat.lightingModel = .physicallyBased
            mat.isDoubleSided = m.doubleSided ?? false

            if let pbr = m.pbrMetallicRoughness {
                if let img = textureImage(index: pbr.baseColorTexture?.index, doc: doc, images: images) {
                    mat.diffuse.contents = img
                } else if let f = pbr.baseColorFactor, f.count >= 4 {
                    mat.diffuse.contents = UIColor(red: CGFloat(f[0]), green: CGFloat(f[1]), blue: CGFloat(f[2]), alpha: CGFloat(f[3]))
                } else {
                    mat.diffuse.contents = UIColor(white: 0.78, alpha: 1.0)
                }

                if let mrImg = textureImage(index: pbr.metallicRoughnessTexture?.index, doc: doc, images: images) {
                    mat.metalness.contents = mrImg
                    mat.roughness.contents = mrImg
                } else {
                    mat.metalness.contents = NSNumber(value: pbr.metallicFactor ?? 0.35)
                    mat.roughness.contents = NSNumber(value: pbr.roughnessFactor ?? 0.45)
                }
            }

            if let nImg = textureImage(index: m.normalTexture?.index, doc: doc, images: images) {
                mat.normal.contents = nImg
            }
            if let eImg = textureImage(index: m.emissiveTexture?.index, doc: doc, images: images) {
                mat.emission.contents = eImg
            } else if let e = m.emissiveFactor, e.count >= 3, (e[0] + e[1] + e[2]) > 0 {
                mat.emission.contents = UIColor(red: CGFloat(e[0]), green: CGFloat(e[1]), blue: CGFloat(e[2]), alpha: 1.0)
            }

            if m.alphaMode == "BLEND" {
                mat.transparencyMode = .aOne
                mat.writesToDepthBuffer = false
                if m.name == "glass" {
                    mat.transparency = 0.42
                } else if m.name == "ghost" {
                    mat.transparency = 0.28
                }
            }
            return mat
        }
    }

    private static func buildMeshGeometries(doc: GLTFDocument, bin: Data, materials: [SCNMaterial]) -> [[SCNGeometry]] {
        guard let meshes = doc.meshes else { return [] }
        return meshes.map { mesh in
            mesh.primitives.compactMap { prim in
                var sources: [SCNGeometrySource] = []
                if let posAccIdx = prim.attributes["POSITION"],
                   let posData = extractAccessorData(index: posAccIdx, doc: doc, bin: bin) {
                    sources.append(SCNGeometrySource(
                        data: posData.data,
                        semantic: .vertex,
                        vectorCount: posData.count,
                        usesFloatComponents: true,
                        componentsPerVector: 3,
                        bytesPerComponent: 4,
                        dataOffset: 0,
                        dataStride: 12
                    ))
                }
                if let normAccIdx = prim.attributes["NORMAL"],
                   let normData = extractAccessorData(index: normAccIdx, doc: doc, bin: bin) {
                    sources.append(SCNGeometrySource(
                        data: normData.data,
                        semantic: .normal,
                        vectorCount: normData.count,
                        usesFloatComponents: true,
                        componentsPerVector: 3,
                        bytesPerComponent: 4,
                        dataOffset: 0,
                        dataStride: 12
                    ))
                }
                if let uvAccIdx = prim.attributes["TEXCOORD_0"],
                   let uvData = extractAccessorData(index: uvAccIdx, doc: doc, bin: bin) {
                    sources.append(SCNGeometrySource(
                        data: uvData.data,
                        semantic: .texcoord,
                        vectorCount: uvData.count,
                        usesFloatComponents: true,
                        componentsPerVector: 2,
                        bytesPerComponent: 4,
                        dataOffset: 0,
                        dataStride: 8
                    ))
                }
                guard !sources.isEmpty else { return nil }

                var elements: [SCNGeometryElement] = []
                if let idxAcc = prim.indices, let idxData = extractAccessorData(index: idxAcc, doc: doc, bin: bin) {
                    let bpi = idxData.componentType == 5125 ? 4 : 2
                    elements.append(SCNGeometryElement(
                        data: idxData.data,
                        primitiveType: .triangles,
                        primitiveCount: idxData.count / 3,
                        bytesPerIndex: bpi
                    ))
                }
                let geom = SCNGeometry(sources: sources, elements: elements)
                if let matIdx = prim.material, let mat = materials[safe: matIdx] {
                    geom.materials = [mat]
                }
                return geom
            }
        }
    }

    private struct AccessorSlice {
        let data: Data
        let count: Int
        let componentType: Int
    }

    private static func extractAccessorData(index: Int, doc: GLTFDocument, bin: Data) -> AccessorSlice? {
        guard let acc = doc.accessors?[safe: index],
              let bvIdx = acc.bufferView,
              let bv = doc.bufferViews?[safe: bvIdx] else { return nil }

        let compCount: Int
        switch acc.type {
        case "SCALAR": compCount = 1
        case "VEC2": compCount = 2
        case "VEC3": compCount = 3
        case "VEC4": compCount = 4
        default: compCount = 1
        }
        let compBytes = acc.componentType == 5123 ? 2 : 4
        let elemSize = compCount * compBytes
        let totalBytes = acc.count * elemSize
        let start = (bv.byteOffset ?? 0) + (acc.byteOffset ?? 0)
        let end = min(bin.count, start + totalBytes)
        guard start < end else { return nil }
        return AccessorSlice(data: bin.subdata(in: start..<end), count: acc.count, componentType: acc.componentType)
    }

    private static func buildNode(index: Int, doc: GLTFDocument, meshGeometries: [[SCNGeometry]]) -> SCNNode? {
        guard let gltfNode = doc.nodes?[safe: index] else { return nil }
        let node = SCNNode()
        node.name = gltfNode.name

        if let m = gltfNode.matrix, m.count == 16 {
            node.transform = SCNMatrix4(
                m11: m[0], m12: m[1], m13: m[2], m14: m[3],
                m21: m[4], m22: m[5], m23: m[6], m24: m[7],
                m31: m[8], m32: m[9], m33: m[10], m34: m[11],
                m41: m[12], m42: m[13], m43: m[14], m44: m[15]
            )
        } else {
            if let t = gltfNode.translation, t.count == 3 {
                node.position = SCNVector3(t[0], t[1], t[2])
            }
            if let r = gltfNode.rotation, r.count == 4 {
                node.orientation = SCNQuaternion(r[0], r[1], r[2], r[3])
            }
            if let s = gltfNode.scale, s.count == 3 {
                node.scale = SCNVector3(s[0], s[1], s[2])
            }
        }

        if let meshIdx = gltfNode.mesh, let geoms = meshGeometries[safe: meshIdx] {
            if geoms.count == 1 {
                node.geometry = geoms[0]
            } else {
                for (pIdx, geom) in geoms.enumerated() {
                    let sub = SCNNode(geometry: geom)
                    sub.name = "\(gltfNode.name ?? "mesh")_p\(pIdx)"
                    node.addChildNode(sub)
                }
            }
        }

        for childIdx in gltfNode.children ?? [] {
            if let child = buildNode(index: childIdx, doc: doc, meshGeometries: meshGeometries) {
                node.addChildNode(child)
            }
        }
        return node
    }
}

private extension Data {
    func readUInt32LE(at offset: Int) -> UInt32 {
        var val: UInt32 = 0
        _ = Swift.withUnsafeMutableBytes(of: &val) { copyBytes(to: $0, from: offset..<(offset + 4)) }
        return UInt32(littleEndian: val)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
