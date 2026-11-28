import Foundation

struct GitHubRelease: Decodable {
    let tag_name: String
    let html_url: URL
    let draft: Bool
}

enum UpdateFailure: LocalizedError {
    case invalidRepository, invalidResponse, noReleases, status(Int)

    var errorDescription: String? {
        switch self {
        case .invalidRepository: String(localized: "Set a public GitHub repository in Advanced to enable update checking.")
        case .invalidResponse: String(localized: "GitHub returned release information PrismLauncher could not read.")
        case .noReleases: String(localized: "No matching public release was found for this repository.")
        case .status(let code): String(localized: "GitHub returned HTTP \(code). Try again later.")
        }
    }
}

enum Updates {
    static func latest(repository: String, includePrereleases: Bool) async throws -> GitHubRelease {
        let endpoint = includePrereleases ? "releases?per_page=30" : "releases/latest"
        guard ReleaseVersion.validRepository(repository),
              let url = URL(string: "https://api.github.com/repos/\(repository)/\(endpoint)") else {
            throw UpdateFailure.invalidRepository
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw UpdateFailure.invalidResponse }
        if status == 404 { throw UpdateFailure.noReleases }
        guard status == 200 else { throw UpdateFailure.status(status) }

        let releases = includePrereleases
            ? try JSONDecoder().decode([GitHubRelease].self, from: data)
            : [try JSONDecoder().decode(GitHubRelease.self, from: data)]
        let verified = releases.compactMap { release -> (ReleaseVersion, GitHubRelease)? in
            guard !release.draft, release.html_url.scheme == "https", release.html_url.host == "github.com",
                  release.html_url.path.lowercased().hasPrefix("/\(repository.lowercased())/releases/tag/"),
                  let version = ReleaseVersion(release.tag_name) else { return nil }
            return (version, release)
        }
        if let latest = verified.max(by: { $0.0 < $1.0 }) { return latest.1 }
        throw releases.isEmpty ? UpdateFailure.noReleases : UpdateFailure.invalidResponse
    }
}
