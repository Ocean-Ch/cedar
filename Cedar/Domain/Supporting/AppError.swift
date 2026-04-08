enum AppError: Error {
    case notFound
    case validationFailed(String)
    case databaseError(Error)
    case unknown
}
