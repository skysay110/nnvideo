import Foundation
import CommonCrypto

/// base64 + AES-128-ECB + PKCS7 —— 与服务端约定的解密方式
enum Crypto {
    static func key(for path: String) -> [UInt8] {
        var k = Array(path.utf8.prefix(16))
        while k.count < 16 { k.append(0x30) }   // 补 '0'
        return k
    }

    static func decrypt(base64 body: String, path: String) -> Data? {
        guard let raw = Data(base64Encoded: body, options: [.ignoreUnknownCharacters]) else { return nil }
        guard raw.count % 16 == 0, !raw.isEmpty else { return nil }
        let key = self.key(for: path)
        var out = [UInt8](repeating: 0, count: raw.count + kCCBlockSizeAES128)
        var moved = 0
        let status = raw.withUnsafeBytes { rawPtr -> CCCryptorStatus in
            key.withUnsafeBytes { keyPtr -> CCCryptorStatus in
                CCCrypt(CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyPtr.baseAddress, key.count,
                        nil,
                        rawPtr.baseAddress, raw.count,
                        &out, out.count,
                        &moved)
            }
        }
        guard status == kCCSuccess else { return nil }
        var data = Data(out.prefix(moved))
        // 去 PKCS7
        if let last = data.last, last >= 1, last <= 16, Int(last) <= data.count {
            let pad = Int(last)
            let tail = data.suffix(pad)
            if tail.allSatisfy({ $0 == last }) {
                data.removeLast(pad)
                return data
            }
        }
        while data.last == 0 { data.removeLast() }
        return data
    }

    /// AES-128-CBC + PKCS7 解密（封面图 aes_raw 用）
    static func decryptCBC(_ raw: Data, key: [UInt8], iv: [UInt8]) -> Data? {
        guard raw.count % 16 == 0, !raw.isEmpty, key.count == 16, iv.count == 16 else { return nil }
        var out = [UInt8](repeating: 0, count: raw.count + kCCBlockSizeAES128)
        var moved = 0
        let status = raw.withUnsafeBytes { rawPtr -> CCCryptorStatus in
            key.withUnsafeBytes { keyPtr -> CCCryptorStatus in
                iv.withUnsafeBytes { ivPtr -> CCCryptorStatus in
                    CCCrypt(CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(0),
                            keyPtr.baseAddress, key.count,
                            ivPtr.baseAddress,
                            rawPtr.baseAddress, raw.count,
                            &out, out.count,
                            &moved)
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        var data = Data(out.prefix(moved))
        if let last = data.last, last >= 1, last <= 16, Int(last) <= data.count {
            let pad = Int(last)
            let tail = data.suffix(pad)
            if tail.allSatisfy({ $0 == last }) {
                data.removeLast(pad)
                return data
            }
        }
        return data
    }

    /// 任意长度密钥的 AES-CBC 解密（src24 委托接口是 AES-256-CBC + base64）
    static func decryptCBCAny(_ raw: Data, key: Data, iv: Data, stripPad: Bool = true) -> Data? {
        guard !raw.isEmpty, raw.count % 16 == 0, !key.isEmpty, !iv.isEmpty else { return nil }
        var out = [UInt8](repeating: 0, count: raw.count + kCCBlockSizeAES128)
        var moved = 0
        let status = raw.withUnsafeBytes { rawPtr -> CCCryptorStatus in
            key.withUnsafeBytes { keyPtr -> CCCryptorStatus in
                iv.withUnsafeBytes { ivPtr -> CCCryptorStatus in
                    CCCrypt(CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(0),
                            keyPtr.baseAddress, key.count,
                            ivPtr.baseAddress,
                            rawPtr.baseAddress, raw.count,
                            &out, out.count,
                            &moved)
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        var data = Data(out.prefix(moved))
        if stripPad, let last = data.last, last >= 1, last <= 16, Int(last) <= data.count {
            let pad = Int(last)
            let tail = data.suffix(pad)
            if tail.allSatisfy({ $0 == last }) {
                data.removeLast(pad)
            }
        }
        return data
    }

    /// AES-128-CBC 原始解密（不剥 PKCS7，HLS 分片用）
    static func aesCBCDecryptRaw(_ raw: Data, key: Data, iv: [UInt8]) -> Data? {
        guard raw.count % 16 == 0, !raw.isEmpty, key.count == 16, iv.count == 16 else { return nil }
        var out = [UInt8](repeating: 0, count: raw.count + kCCBlockSizeAES128)
        var moved = 0
        let status = raw.withUnsafeBytes { rawPtr -> CCCryptorStatus in
            key.withUnsafeBytes { keyPtr -> CCCryptorStatus in
                iv.withUnsafeBytes { ivPtr -> CCCryptorStatus in
                    CCCrypt(CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(0),
                            keyPtr.baseAddress, key.count,
                            ivPtr.baseAddress,
                            rawPtr.baseAddress, raw.count,
                            &out, out.count,
                            &moved)
                }
            }
        }
        guard status == kCCSuccess, moved > 0 else { return nil }
        return Data(out.prefix(moved))
    }

    /// AES-128-ECB + PKCS7 解密（封面图 aes_ecb_base64 用）
    static func decryptECB(_ raw: Data, key: [UInt8]) -> Data? {
        guard raw.count % 16 == 0, !raw.isEmpty, key.count == 16 else { return nil }
        var out = [UInt8](repeating: 0, count: raw.count + kCCBlockSizeAES128)
        var moved = 0
        let status = raw.withUnsafeBytes { rawPtr -> CCCryptorStatus in
            key.withUnsafeBytes { keyPtr -> CCCryptorStatus in
                CCCrypt(CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyPtr.baseAddress, key.count,
                        nil,
                        rawPtr.baseAddress, raw.count,
                        &out, out.count,
                        &moved)
            }
        }
        guard status == kCCSuccess else { return nil }
        var data = Data(out.prefix(moved))
        if let last = data.last, last >= 1, last <= 16, Int(last) <= data.count {
            let pad = Int(last)
            let tail = data.suffix(pad)
            if tail.allSatisfy({ $0 == last }) {
                data.removeLast(pad)
                return data
            }
        }
        return data
    }
}
