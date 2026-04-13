import Foundation

actor OllamaService {
    static let shared = OllamaService()

    private let baseURL = URL(string: "http://localhost:11434")!

    // MARK: - API Types

    struct GenerateRequest: Encodable {
        let model: String
        let prompt: String
        let stream: Bool = false
        let think: Bool = false
        let options: Options?

        struct Options: Encodable {
            let temperature: Double
            let num_predict: Int
        }
    }

    struct GenerateResponse: Decodable {
        let response: String
    }

    // MARK: - Public API

    func generate(prompt: String, model: String, numPredict: Int = 50, timeout: TimeInterval = 30) async throws -> String {
        let url = baseURL.appendingPathComponent("api/generate")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = timeout

        let body = GenerateRequest(
            model: model,
            prompt: prompt,
            options: .init(temperature: 0.1, num_predict: numPredict)
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw OllamaError.serverError("Invalid response")
        }

        guard httpResponse.statusCode == 200 else {
            if httpResponse.statusCode == 404 {
                throw OllamaError.modelNotFound(model)
            }
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw OllamaError.serverError(body)
        }

        let decoded = try JSONDecoder().decode(GenerateResponse.self, from: data)
        return decoded.response
    }

    func isAvailable() async -> Bool {
        do {
            var request = URLRequest(url: baseURL)
            request.timeoutInterval = 3
            let (data, _) = try await URLSession.shared.data(for: request)
            return String(data: data, encoding: .utf8)?.contains("Ollama") == true
        } catch {
            return false
        }
    }
}

// MARK: - Errors

enum OllamaError: LocalizedError {
    case notRunning
    case modelNotFound(String)
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .notRunning:
            return "Ollama n'est pas lance. Demarrez-le avec 'ollama serve' dans le Terminal."
        case .modelNotFound(let model):
            return "Modele '\(model)' introuvable. Lancez : ollama pull \(model)"
        case .serverError(let detail):
            return "Erreur Ollama : \(detail)"
        }
    }
}
