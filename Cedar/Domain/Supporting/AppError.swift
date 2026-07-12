import Foundation

enum AppError: Error {
    case notFound
    case validationFailed(String)
    case databaseError(Error)
    case unknown
}

extension AppError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notFound: return "Not found"
        case .validationFailed(let message): return message
        case .databaseError(let error): return "Database error: \(error.localizedDescription)"
        case .unknown: return "An unknown error occurred"
        }
    }
}
