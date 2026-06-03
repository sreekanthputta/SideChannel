import Foundation

final class SAPAICoreLLMAdapter: LLMAdapter {
    let name = "SAP AI Core"
    private let credentials: SAPCredentials
    private let model: String
    private var tokenCache = TokenCache()
    private var cachedDeploymentId: String?
    private var isAnthropicModel = false

    init(credentialsJson: String, model: String = "gpt-4") throws {
        credentials = try JSONDecoder().decode(SAPCredentials.self, from: Data(credentialsJson.utf8))
        self.model = model
    }

    func warmup() async {
        _ = try? await getToken()
        _ = try? await getDeploymentId()
    }

    func chat(messages: [LLMMessage]) async throws -> String {
        let token = try await getToken()
        let deploymentId = try await getDeploymentId()

        let baseURL = "\(credentials.serviceurls.AI_API_URL)/v2/inference/deployments/\(deploymentId)"

        var request: URLRequest
        if isAnthropicModel {
            let url = URL(string: "\(baseURL)/invoke?api-version=2024-02-01")!
            let body: [String: Any] = [
                "anthropic_version": "bedrock-2023-05-31",
                "max_tokens": 1024,
                "messages": messages.filter { $0.role != "system" }.map { ["role": $0.role, "content": $0.content] },
                "system": messages.first(where: { $0.role == "system" })?.content ?? ""
            ]
            request = URLRequest(url: url)
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } else {
            let url = URL(string: "\(baseURL)/chat/completions?api-version=2024-02-01")!
            let body: [String: Any] = [
                "messages": messages.map { ["role": $0.role, "content": $0.content] },
                "temperature": 0.3,
                "max_tokens": 1024
            ]
            request = URLRequest(url: url)
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("default", forHTTPHeaderField: "AI-Resource-Group")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw LLMError.apiError(status, String(data: data, encoding: .utf8) ?? "")
        }

        if isAnthropicModel {
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let content = json["content"] as? [[String: Any]],
                  let text = content.first?["text"] as? String else {
                throw LLMError.apiError(0, "Invalid Anthropic response format")
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                throw LLMError.apiError(0, "Invalid response format")
            }
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    func streamChat(messages: [LLMMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let token = try await getToken()
                    let deploymentId = try await getDeploymentId()
                    let baseURL = "\(credentials.serviceurls.AI_API_URL)/v2/inference/deployments/\(deploymentId)"

                    var request: URLRequest
                    if isAnthropicModel {
                        let url = URL(string: "\(baseURL)/invoke-with-response-stream?api-version=2024-02-01")!
                        let body: [String: Any] = [
                            "anthropic_version": "bedrock-2023-05-31",
                            "max_tokens": 1024,
                            "messages": messages.filter { $0.role != "system" }.map { ["role": $0.role, "content": $0.content] },
                            "system": messages.first(where: { $0.role == "system" })?.content ?? ""
                        ]
                        request = URLRequest(url: url)
                        request.httpBody = try JSONSerialization.data(withJSONObject: body)
                    } else {
                        let url = URL(string: "\(baseURL)/chat/completions?api-version=2024-02-01")!
                        let body: [String: Any] = [
                            "messages": messages.map { ["role": $0.role, "content": $0.content] },
                            "temperature": 0.3,
                            "max_tokens": 1024,
                            "stream": true
                        ]
                        request = URLRequest(url: url)
                        request.httpBody = try JSONSerialization.data(withJSONObject: body)
                    }

                    request.httpMethod = "POST"
                    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    request.setValue("default", forHTTPHeaderField: "AI-Resource-Group")
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else {
                        continuation.finish(throwing: LLMError.apiError(status, "Stream failed"))
                        return
                    }

                    for try await line in bytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let payload = String(line.dropFirst(6))
                        if payload == "[DONE]" { break }
                        guard let data = payload.data(using: .utf8),
                              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

                        if self.isAnthropicModel {
                            // Anthropic: content_block_delta events have delta.text
                            if json["type"] as? String == "content_block_delta",
                               let delta = json["delta"] as? [String: Any],
                               let text = delta["text"] as? String {
                                continuation.yield(text)
                            } else if json["type"] as? String == "message_stop" {
                                break
                            }
                        } else {
                            if let choices = json["choices"] as? [[String: Any]],
                               let delta = choices.first?["delta"] as? [String: Any],
                               let content = delta["content"] as? String {
                                continuation.yield(content)
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private func getToken() async throws -> String {
        if let cached = tokenCache.token, Date() < tokenCache.expiry {
            return cached
        }

        let url = URL(string: "\(credentials.url)/oauth/token?grant_type=client_credentials")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let basic = Data("\(credentials.clientid):\(credentials.clientsecret)".utf8).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")

        let (data, _) = try await retry { try await URLSession.shared.data(for: request) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String else {
            throw LLMError.apiError(0, "Token request failed")
        }

        let expiry = Date().addingTimeInterval((json["expires_in"] as? Double ?? 43200) - 60)
        tokenCache = TokenCache(token: token, expiry: expiry)
        return token
    }

    private func getDeploymentId() async throws -> String {
        if let cached = cachedDeploymentId { return cached }

        let token = try await getToken()
        let url = URL(string: "\(credentials.serviceurls.AI_API_URL)/v2/lm/deployments?scenarioId=foundation-models&status=RUNNING")!
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("default", forHTTPHeaderField: "AI-Resource-Group")

        let (data, _) = try await retry { try await URLSession.shared.data(for: request) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let resources = json["resources"] as? [[String: Any]] else {
            throw LLMError.apiError(0, "Failed to list deployments")
        }

        for dep in resources {
            guard let id = dep["id"] as? String else { continue }
            if let configName = dep["configurationName"] as? String,
               configName.localizedCaseInsensitiveContains(model) {
                cachedDeploymentId = id
                isAnthropicModel = configName.localizedCaseInsensitiveContains("anthropic")
                return id
            }
        }
        throw LLMError.apiError(0, "No '\(model)' deployment found")
    }

    private func retry<T>(maxAttempts: Int = 3, _ block: () async throws -> T) async throws -> T {
        var lastError: Error?
        for attempt in 1...maxAttempts {
            do {
                return try await block()
            } catch {
                lastError = error
                Log.error("SAP AI Core retry \(attempt)/\(maxAttempts): \(error.localizedDescription)")
                if attempt < maxAttempts {
                    try? await Task.sleep(for: .seconds(Double(attempt)))
                }
            }
        }
        throw lastError!
    }
}
