import Foundation
import Observation

/// App-wide state: the API client and whether we have a session.
@MainActor
@Observable
final class AppModel {
    let api: APIClient
    private(set) var isLoggedIn: Bool

    init() {
        let token = TokenStore.load()
        api = APIClient(baseURL: Config.apiBaseURL, token: token)
        isLoggedIn = token != nil
        // Any 401 (expired or revoked token) sends the user back to login.
        api.onUnauthorized = { [weak self] in self?.logout() }
    }

    func didLogin(token: String) {
        TokenStore.save(token)
        api.token = token
        isLoggedIn = true
    }

    func logout() {
        TokenStore.delete()
        api.token = nil
        isLoggedIn = false
    }
}
