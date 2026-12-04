import Crypto
import Foundation
import os
import SwiftASN1
import X509

public final class CertificateAuthority: @unchecked Sendable {
    public let directory: URL
    public let certificatePEM: String
    public let certificateDER: Data
    public let displayName = "Flowkit CA"

    private let issuerKey: Certificate.PrivateKey
    private let issuerName: DistinguishedName
    private let leafKey: P256.Signing.PrivateKey
    private let cache = OSAllocatedUnfairLock(initialState: [String: CachedLeaf]())

    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let certURL = directory.appendingPathComponent("ca.pem")
        let keyURL = directory.appendingPathComponent("ca-key.pem")
        let leafURL = directory.appendingPathComponent("leaf-key.pem")
        let derURL = directory.appendingPathComponent("ca.cer")

        let issuerName = try DistinguishedName {
            CommonName("Flowkit CA")
            OrganizationName("Flowkit")
        }
        self.issuerName = issuerName

        if FileManager.default.fileExists(atPath: certURL.path),
           FileManager.default.fileExists(atPath: keyURL.path),
           FileManager.default.fileExists(atPath: leafURL.path) {
            let certPEM = try String(contentsOf: certURL, encoding: .utf8)
            let keyPEM = try String(contentsOf: keyURL, encoding: .utf8)
            let leafPEM = try String(contentsOf: leafURL, encoding: .utf8)
            _ = try Certificate(pemEncoded: certPEM)
            self.certificatePEM = certPEM
            self.certificateDER = try Data(contentsOf: derURL)
            self.issuerKey = Certificate.PrivateKey(try P256.Signing.PrivateKey(pemRepresentation: keyPEM))
            self.leafKey = try P256.Signing.PrivateKey(pemRepresentation: leafPEM)
        } else {
            let signingKey = P256.Signing.PrivateKey()
            let issuerKey = Certificate.PrivateKey(signingKey)
            let now = Date()
            let extensions = try Certificate.Extensions {
                Critical(BasicConstraints.isCertificateAuthority(maxPathLength: nil))
                Critical(KeyUsage(digitalSignature: true, keyCertSign: true, cRLSign: true))
            }
            let certificate = try Certificate(
                version: .v3,
                serialNumber: Certificate.SerialNumber(),
                publicKey: issuerKey.publicKey,
                notValidBefore: now.addingTimeInterval(-3600),
                notValidAfter: now.addingTimeInterval(86400 * 3650),
                issuer: issuerName,
                subject: issuerName,
                signatureAlgorithm: .ecdsaWithSHA256,
                extensions: extensions,
                issuerPrivateKey: issuerKey
            )
            let pem = try certificate.serializeAsPEM().pemString
            var serializer = DER.Serializer()
            try serializer.serialize(certificate)
            let der = Data(serializer.serializedBytes)
            try pem.write(to: certURL, atomically: true, encoding: .utf8)
            try signingKey.pemRepresentation.write(to: keyURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyURL.path)
            let leafKey = P256.Signing.PrivateKey()
            try leafKey.pemRepresentation.write(to: leafURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: leafURL.path)
            try der.write(to: derURL, options: .atomic)
            self.certificatePEM = pem
            self.certificateDER = der
            self.issuerKey = issuerKey
            self.leafKey = leafKey
        }
    }

    public var certificateURL: URL {
        directory.appendingPathComponent("ca.cer")
    }

    public func leafPEM(for host: String) throws -> (certificate: String, privateKey: String) {
        let key = host.lowercased()
        if let cached = cache.withLock({ $0[key] }), cached.expires > Date() {
            return (cached.certificatePEM, leafKey.pemRepresentation)
        }
        let now = Date()
        let subject = try DistinguishedName {
            CommonName(String(host.prefix(64)))
        }
        let names = try subjectAlternativeNames(for: host)
        let extensions = try Certificate.Extensions {
            Critical(BasicConstraints.notCertificateAuthority)
            Critical(KeyUsage(digitalSignature: true))
            try ExtendedKeyUsage([.serverAuth])
            names
        }
        let certificate = try Certificate(
            version: .v3,
            serialNumber: Certificate.SerialNumber(),
            publicKey: Certificate.PrivateKey(leafKey).publicKey,
            notValidBefore: now.addingTimeInterval(-3600),
            notValidAfter: now.addingTimeInterval(86400),
            issuer: issuerName,
            subject: subject,
            signatureAlgorithm: .ecdsaWithSHA256,
            extensions: extensions,
            issuerPrivateKey: issuerKey
        )
        let pem = try certificate.serializeAsPEM().pemString
        let cached = CachedLeaf(certificatePEM: pem, expires: now.addingTimeInterval(20 * 3600))
        cache.withLock { $0[key] = cached }
        return (pem, leafKey.pemRepresentation)
    }

    public func verifyLeaf(host: String) throws -> Bool {
        let pem = try leafPEM(for: host).certificate
        let leaf = try Certificate(pemEncoded: pem)
        let parent = try Certificate(pemEncoded: certificatePEM)
        return parent.publicKey.isValidSignature(leaf.signature, for: leaf)
    }

    private func subjectAlternativeNames(for host: String) throws -> SubjectAlternativeNames {
        if let address = ipv4(host) {
            return SubjectAlternativeNames([.ipAddress(address)])
        }
        return SubjectAlternativeNames([.dnsName(host)])
    }

    private func ipv4(_ host: String) -> ASN1OctetString? {
        let parts = host.split(separator: ".")
        guard parts.count == 4 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard let value = UInt8(part) else { return nil }
            bytes.append(value)
        }
        return ASN1OctetString(contentBytes: bytes[...])
    }
}

private struct CachedLeaf {
    var certificatePEM: String
    var expires: Date
}
