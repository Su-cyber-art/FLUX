import AuthenticationServices
import Foundation
import SwiftUI

enum NativePasskeys {
    static func supports(_ panel: URL, bundle: Bundle = .main) -> Bool {
        guard let signedDomain = bundle.object(forInfoDictionaryKey: "FLUXPasskeyDomain") as? String,
              !signedDomain.isEmpty, let host = panel.host else { return false }
        return panel.scheme?.lowercased() == "https"
            && (panel.port == nil || panel.port == 443)
            && host.caseInsensitiveCompare(signedDomain) == .orderedSame
    }

    @MainActor
    static func signIn(panel: URL, with controller: AuthorizationController) async throws -> LoginResult {
        let api = PanelAPI(panel: panel)
        let ceremony = try await api.beginPasskeyLogin()
        let options = ceremony.options.publicKey
        let provider = try provider(panel: panel, relyingParty: options.rpId)
        let request = provider.createCredentialAssertionRequest(challenge: options.challenge.data)
        request.userVerificationPreference = .required
        request.allowedCredentials = (options.allowCredentials ?? []).map {
            ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0.id.data)
        }
        let result = try await controller.performRequest(request)
        guard case .passkeyAssertion(let assertion) = result else {
            throw PanelError.invalidInput("系统未返回通行证密钥。")
        }
        let payload = EncodedPasskey(id: assertion.credentialID, response: PasskeyAssertionResponse(
            authenticatorData: PasskeyBytes(assertion.rawAuthenticatorData),
            clientDataJSON: PasskeyBytes(assertion.rawClientDataJSON),
            signature: PasskeyBytes(assertion.signature),
            userHandle: PasskeyBytes(assertion.userID)
        ))
        return try await api.finishPasskeyLogin(sessionId: ceremony.sessionId, credential: payload)
    }

    @MainActor
    static func register(
        session: PanelSession, name: String, password: String, with controller: AuthorizationController
    ) async throws {
        let ceremony = try await session.api.beginPasskeyRegistration(password: password)
        let options = ceremony.options.publicKey
        let provider = try provider(panel: session.panel, relyingParty: options.rp.id)
        let request = provider.createCredentialRegistrationRequest(
            challenge: options.challenge.data, name: options.user.name, userID: options.user.id.data
        )
        request.userVerificationPreference = .required
        request.excludedCredentials = options.excludeCredentials?.map {
            ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0.id.data)
        }
        let result = try await controller.performRequest(request)
        guard case .passkeyRegistration(let registration) = result,
              let attestation = registration.rawAttestationObject else {
            throw PanelError.invalidInput("系统未返回可登记的通行证密钥。")
        }
        let payload = EncodedPasskey(id: registration.credentialID, response: PasskeyRegistrationResponse(
            attestationObject: PasskeyBytes(attestation), clientDataJSON: PasskeyBytes(registration.rawClientDataJSON)
        ))
        try await session.api.finishPasskeyRegistration(sessionId: ceremony.sessionId, name: name, credential: payload)
    }

    private static func provider(panel: URL, relyingParty: String) throws -> ASAuthorizationPlatformPublicKeyCredentialProvider {
        guard supports(panel), let host = panel.host, host.caseInsensitiveCompare(relyingParty) == .orderedSame else {
            throw PanelError.invalidInput("此面板的通行证密钥域名与 iPhone App 的关联域名不匹配。")
        }
        return ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: relyingParty)
    }
}
