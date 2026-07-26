import Foundation

struct GeminiAPIConfiguration {
    static let defaultModel = "gemini-3.6-flash"
    static let placeholderAPIKey = "YOUR_GEMINI_API_KEY_HERE"

    let apiKey: String
    let model: String

    static func fromBundle(_ bundle: Bundle = .main) throws -> Self {
        let environmentKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"]
        let bundledKey = bundle.object(
            forInfoDictionaryKey: "GEMINI_API_KEY"
        ) as? String
        let apiKey = (environmentKey ?? bundledKey ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !apiKey.isEmpty, apiKey != placeholderAPIKey else {
            throw GeminiAPIError.missingAPIKey
        }

        let configuredModel = (
            bundle.object(forInfoDictionaryKey: "GEMINI_MODEL") as? String
        )?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = configuredModel.flatMap { $0.isEmpty ? nil : $0 }
            ?? defaultModel

        guard model.range(
            of: #"^[A-Za-z0-9._-]+$"#,
            options: .regularExpression
        ) != nil else {
            throw GeminiAPIError.invalidModelName
        }

        return Self(apiKey: apiKey, model: model)
    }
}

protocol UserPresentableGlanceError: Error {
    var spokenMessage: String { get }
}

enum GeminiAPIError: LocalizedError, UserPresentableGlanceError {
    case missingAPIKey
    case invalidModelName
    case imageConversionFailed
    case invalidResponse
    case emptyResponse
    case requestFailed(statusCode: Int, message: String?)
    case network(URLError)
    case other(Error)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "Gemini API key is not configured."
        case .invalidModelName:
            "Gemini model name contains unsupported characters."
        case .imageConversionFailed:
            "The camera frame could not be converted to JPEG."
        case .invalidResponse:
            "Gemini returned an invalid response."
        case .emptyResponse:
            "Gemini returned no answer."
        case let .requestFailed(statusCode, message):
            "Gemini request failed with HTTP \(statusCode)"
                + (message.map { ": \($0)" } ?? "")
        case let .network(error):
            "Network error: \(error.localizedDescription)"
        case let .other(error):
            error.localizedDescription
        }
    }

    var spokenMessage: String {
        switch self {
        case .missingAPIKey:
            "Gemini is not configured. Add the API key in Secrets dot x c config."
        case .invalidModelName:
            "The Gemini model configuration is invalid."
        case .imageConversionFailed:
            "I couldn't prepare the camera image. Please try again."
        case let .requestFailed(statusCode, _):
            switch statusCode {
            case 401, 403:
                "The Gemini API key was rejected. Check the key and try again."
            case 429:
                "Gemini is temporarily rate limited. Please wait a moment and try again."
            case 500...599:
                "Gemini is temporarily unavailable. Please try again."
            default:
                "I couldn't send that image to Gemini. Please try again."
            }
        case .network:
            "I couldn't reach Gemini. Check the internet connection and try again."
        case .invalidResponse, .emptyResponse, .other:
            "I couldn't understand Gemini's response. Please try again."
        }
    }
}

/// Cloud vision fallback used by the emergency demo build.
///
/// The API key is supplied through the generated Info.plist from an ignored
/// local xcconfig. This avoids committing the key, but a key embedded in a
/// client app can still be extracted; production builds should use a proxy.
final class GeminiAPIModelClient: GemmaModelClient {
    private let configuration: GeminiAPIConfiguration
    private let session: URLSession

    init(
        configuration: GeminiAPIConfiguration,
        session: URLSession = .shared
    ) {
        self.configuration = configuration
        self.session = session
    }

    func answer(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (Result<ModelAnswer, Error>) -> Void
    ) {
        guard let imageData = ImageConversion.jpegData(
            from: frame.image,
            quality: 0.78
        ) else {
            completion(.failure(GeminiAPIError.imageConversionFailed))
            return
        }

        do {
            let request = try makeRequest(
                imageData: imageData,
                prompt: PromptBuilder.prompt(for: intent),
                maxOutputTokens: maxOutputTokens(for: intent)
            )

            session.dataTask(with: request) { data, response, error in
                let result = Self.parseResponse(
                    data: data,
                    response: response,
                    error: error,
                    intent: intent
                )
                DispatchQueue.main.async {
                    completion(result)
                }
            }
            .resume()
        } catch let error as GeminiAPIError {
            completion(.failure(error))
        } catch {
            completion(.failure(GeminiAPIError.other(error)))
        }
    }

    private func makeRequest(
        imageData: Data,
        prompt: String,
        maxOutputTokens: Int
    ) throws -> URLRequest {
        guard let url = URL(
            string: "https://generativelanguage.googleapis.com/v1beta/models/"
                + configuration.model
                + ":generateContent"
        ) else {
            throw GeminiAPIError.invalidModelName
        }

        let body: [String: Any] = [
            "system_instruction": [
                "parts": [
                    [
                        "text": """
                        You are Glance, a voice-first visual assistant for blind and low-vision users. \
                        Answer the user's visual question accurately from the supplied camera image. \
                        Never guess when visual evidence is unclear. Use direct, natural language that \
                        is easy to understand when spoken aloud. Follow the task-specific instruction \
                        in the user message.
                        """,
                    ],
                ],
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [
                        [
                            "inline_data": [
                                "mime_type": "image/jpeg",
                                "data": imageData.base64EncodedString(),
                            ],
                        ],
                        ["text": prompt],
                    ],
                ],
            ],
            "generationConfig": [
                "maxOutputTokens": maxOutputTokens,
            ],
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func parseResponse(
        data: Data?,
        response: URLResponse?,
        error: Error?,
        intent: QueryIntent
    ) -> Result<ModelAnswer, Error> {
        if let urlError = error as? URLError {
            return .failure(GeminiAPIError.network(urlError))
        }
        if let error {
            return .failure(GeminiAPIError.other(error))
        }
        guard let httpResponse = response as? HTTPURLResponse, let data else {
            return .failure(GeminiAPIError.invalidResponse)
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let apiError = try? JSONDecoder().decode(
                GeminiErrorEnvelope.self,
                from: data
            )
            return .failure(
                GeminiAPIError.requestFailed(
                    statusCode: httpResponse.statusCode,
                    message: apiError?.error.message
                )
            )
        }

        do {
            let envelope = try JSONDecoder().decode(
                GeminiGenerateContentResponse.self,
                from: data
            )
            let text = envelope.candidates
                .flatMap(\.content.parts)
                .compactMap(\.text)
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !text.isEmpty else {
                return .failure(GeminiAPIError.emptyResponse)
            }
            return .success(ResponseParser.parse(text, intent: intent))
        } catch {
            return .failure(GeminiAPIError.invalidResponse)
        }
    }

    private func maxOutputTokens(for intent: QueryIntent) -> Int {
        if case .readText = intent {
            return 2_048
        }
        return 384
    }
}

private struct GeminiGenerateContentResponse: Decodable {
    let candidates: [Candidate]

    struct Candidate: Decodable {
        let content: Content
    }

    struct Content: Decodable {
        let parts: [Part]
    }

    struct Part: Decodable {
        let text: String?
    }
}

private struct GeminiErrorEnvelope: Decodable {
    let error: APIError

    struct APIError: Decodable {
        let message: String
    }
}
