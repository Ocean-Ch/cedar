import Foundation

/// Which layer set a transaction's `categoryId`. `nil` alongside a nil
/// `categoryId` means uncategorized; `nil` alongside a non-nil `categoryId`
/// only occurs for rows predating the provenance column.
///
/// The auto sources (`rule`, `plaid`, `llm`) are re-derivable: categorization
/// re-runs may overwrite them. `manual` is direct user intent and is never
/// overwritten by any automatic pass.
enum CategorySource: String, Codable, Equatable {
    /// Set by the user — edit form, review UI, or creation with a category.
    case manual
    /// Set by a user-authored deterministic rule (L1).
    case rule
    /// Set by the built-in Plaid PFC map (L2). Applied silently; a wrong
    /// guess is recategorized in place (or fixed for good with a rule).
    case plaid
    /// Set by the on-device LLM layer (L3).
    case llm
}
