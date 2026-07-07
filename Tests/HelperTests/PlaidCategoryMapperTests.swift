import XCTest
@testable import Cedar

/// Layer 1 auto-categorization: the deterministic Plaid PFC → Cedar system
/// category map. Pure function, so these are plain table-driven unit tests.
final class PlaidCategoryMapperTests: XCTestCase {

    /// Resolve a system category's frozen UUID by its (stable) name, so the
    /// assertions read against SystemCategories rather than duplicating literals.
    private func systemId(_ name: String) -> UUID {
        SystemCategories.all.first { $0.name == name }!.id
    }

    private func assertMaps(_ detailed: String?, to name: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(
            PlaidCategoryMapper.cedarCategoryId(forPlaidDetailed: detailed),
            systemId(name), file: file, line: line
        )
    }

    private func assertUnmapped(_ detailed: String?,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(
            PlaidCategoryMapper.cedarCategoryId(forPlaidDetailed: detailed),
            file: file, line: line
        )
    }

    // MARK: - No suggestion

    func test_nilCategory_mapsToNothing() {
        assertUnmapped(nil)
    }

    func test_emptyCategory_mapsToNothing() {
        assertUnmapped("")
    }

    func test_unknownPrimary_mapsToNothing() {
        assertUnmapped("ZZZ_NOT_A_REAL_CATEGORY")
    }

    // MARK: - Transfers deliberately unmapped (paired as transfers, not spending)

    func test_transferIn_mapsToNothing() {
        assertUnmapped("TRANSFER_IN_DEPOSIT")
    }

    func test_transferOut_mapsToNothing() {
        assertUnmapped("TRANSFER_OUT_WITHDRAWAL")
    }

    func test_loanPayments_mapsToNothing() {
        assertUnmapped("LOAN_PAYMENTS_CREDIT_CARD_PAYMENT")
    }

    // MARK: - Primary-level defaults

    func test_foodAndDrink_defaultsToDiningOut() {
        assertMaps("FOOD_AND_DRINK_RESTAURANT", to: "Dining Out")
    }

    func test_barePrimaryToken_stillResolves() {
        assertMaps("FOOD_AND_DRINK", to: "Dining Out")
    }

    func test_transportation_mapsToTransport() {
        assertMaps("TRANSPORTATION_TAXIS_AND_RIDE_SHARES", to: "Transport")
    }

    func test_medical_mapsToHealth() {
        assertMaps("MEDICAL_PRIMARY_CARE", to: "Health")
    }

    func test_travel_mapsToTravel() {
        assertMaps("TRAVEL_FLIGHTS", to: "Travel")
    }

    func test_entertainment_mapsToEntertainment() {
        assertMaps("ENTERTAINMENT_MOVIES_AND_DVDS", to: "Entertainment")
    }

    func test_generalMerchandise_mapsToShopping() {
        assertMaps("GENERAL_MERCHANDISE_ONLINE_MARKETPLACES", to: "Shopping")
    }

    func test_homeImprovement_mapsToHousing() {
        assertMaps("HOME_IMPROVEMENT_HARDWARE", to: "Housing")
    }

    func test_personalCare_mapsToPersonalCare() {
        assertMaps("PERSONAL_CARE_HAIR_AND_BEAUTY", to: "Personal Care")
    }

    func test_bankFees_mapToOther() {
        assertMaps("BANK_FEES_OVERDRAFT_FEES", to: "Other")
    }

    func test_income_defaultsToIncome() {
        assertMaps("INCOME_OTHER_INCOME", to: "Income")
    }

    // MARK: - Detailed-level overrides (differ from their primary default)

    func test_groceries_overrideDiningOut() {
        assertMaps("FOOD_AND_DRINK_GROCERIES", to: "Groceries")
    }

    func test_rent_overrideToHousingNotUtilities() {
        assertMaps("RENT_AND_UTILITIES_RENT", to: "Housing")
    }

    func test_utilities_defaultStillUtilities() {
        assertMaps("RENT_AND_UTILITIES_GAS_AND_ELECTRICITY", to: "Utilities")
    }

    func test_education_overrideFromGeneralServices() {
        assertMaps("GENERAL_SERVICES_EDUCATION", to: "Education")
    }

    func test_wages_overrideToSalary() {
        assertMaps("INCOME_WAGES", to: "Salary")
    }

    func test_dividends_overrideToDividend() {
        assertMaps("INCOME_DIVIDENDS", to: "Dividend")
    }

    func test_interest_overrideToInterest() {
        assertMaps("INCOME_INTEREST_EARNED", to: "Interest")
    }

    func test_taxRefund_overrideToRefund() {
        assertMaps("INCOME_TAX_REFUND", to: "Refund")
    }

    // MARK: - Refinements from observed production data

    func test_otherOther_mapsToOther() {
        assertMaps("OTHER_OTHER", to: "Other")
    }

    func test_incomeSalary_mapsToSalary() {
        assertMaps("INCOME_SALARY", to: "Salary")
    }

    func test_incomeContractor_mapsToFreelance() {
        assertMaps("INCOME_CONTRACTOR", to: "Freelance")
    }
}
