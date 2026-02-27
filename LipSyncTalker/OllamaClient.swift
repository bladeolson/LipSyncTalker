import Foundation
import Combine // Added Combine for ObservableObject

struct OllamaMessage: Codable {
    let role: String
    let content: String
    var images: [String]?
    
    init(role: String, content: String, images: [String]? = nil) {
        self.role = role
        self.content = content
        self.images = images
    }
}

struct OllamaChatRequest: Codable {
    let model: String
    let messages: [OllamaMessage]
    let stream: Bool
}

struct OllamaChatResponse: Codable {
    let message: OllamaMessage?
    let error: String?
}

struct OllamaTagsResponse: Codable {
    let models: [OllamaModel]?
}

struct OllamaModel: Codable {
    let name: String
}

class OllamaClient: ObservableObject {
    private(set) var baseURL: String
    private(set) var port: Int
    
    init(host: String = "Kokoro.local", port: Int = 11434) {
        self.baseURL = host
        self.port = port
    }
    
    func updateSettings(host: String, port: Int) {
        self.baseURL = host
        self.port = port
    }
    
    private func makeURL(path: String) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = baseURL
        components.port = port
        components.path = path
        return components.url
    }
    
    func testConnection() async -> Result<Void, Error> {
        guard let url = makeURL(path: "/api/tags") else {
            return .failure(NSError(domain: "OllamaClient", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]))
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10.0
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            
            if let httpResponse = response as? HTTPURLResponse {
                let statusCode = httpResponse.statusCode
                let responsePreview = String(data: data, encoding: .utf8)?.prefix(500) ?? ""
                
                print("🔍 OllamaClient: GET \(url.absoluteString)")
                print("   Status: \(statusCode)")
                print("   Response preview: \(responsePreview)")
                
                if statusCode == 405 {
                    print("❌ Wrong method for endpoint: GET \(url.absoluteString)")
                    return .failure(NSError(domain: "OllamaClient", code: 405, userInfo: [NSLocalizedDescriptionKey: "Wrong method for endpoint"]))
                }
                
                guard statusCode == 200 else {
                    return .failure(NSError(domain: "OllamaClient", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(statusCode)"]))
                }
            }
            
            return .success(())
        } catch {
            print("❌ OllamaClient testConnection error: \(error.localizedDescription)")
            return .failure(error)
        }
    }
    
    func chatWithVision(model: String, prompt: String, imageBase64: String) async -> Result<String, Error> {
        let messages = [
            OllamaMessage(role: "user", content: prompt, images: [imageBase64])
        ]
        return await chat(model: model, messages: messages)
    }
    
    func chat(model: String, messages: [OllamaMessage]) async -> Result<String, Error> {
        guard let url = makeURL(path: "/api/chat") else {
            return .failure(NSError(domain: "OllamaClient", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]))
        }
        
        let requestBody = OllamaChatRequest(model: model, messages: messages, stream: false)
        
        guard let jsonData = try? JSONEncoder().encode(requestBody) else {
            return .failure(NSError(domain: "OllamaClient", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode request"]))
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData
        request.timeoutInterval = 120.0
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            
            if let httpResponse = response as? HTTPURLResponse {
                let statusCode = httpResponse.statusCode
                let responsePreview = String(data: data, encoding: .utf8)?.prefix(500) ?? ""
                
                print("🔍 OllamaClient: POST \(url.absoluteString)")
                print("   Status: \(statusCode)")
                print("   Response preview: \(responsePreview)")
                
                if statusCode == 405 {
                    print("❌ Wrong method for endpoint: POST \(url.absoluteString)")
                    return .failure(NSError(domain: "OllamaClient", code: 405, userInfo: [NSLocalizedDescriptionKey: "Wrong method for endpoint"]))
                }
                
                guard statusCode == 200 else {
                    return .failure(NSError(domain: "OllamaClient", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(statusCode)"]))
                }
            }
            
            let decoder = JSONDecoder()
            let chatResponse = try decoder.decode(OllamaChatResponse.self, from: data)
            
            if let error = chatResponse.error {
                return .failure(NSError(domain: "OllamaClient", code: -1, userInfo: [NSLocalizedDescriptionKey: error]))
            }
            
            guard let message = chatResponse.message else {
                return .failure(NSError(domain: "OllamaClient", code: -1, userInfo: [NSLocalizedDescriptionKey: "No message in response"]))
            }
            
            return .success(message.content)
        } catch {
            print("❌ OllamaClient chat error: \(error.localizedDescription)")
            return .failure(error)
        }
    }
}
