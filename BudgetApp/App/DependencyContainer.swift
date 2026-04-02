import Foundation

/// Wires concrete repositories into use cases. The only place in the app where concrete types are instantiated.
class DependencyContainer {
    let db: AppDatabase

    lazy var transactionRepo: TransactionRepositoryProtocol = GRDBTransactionRepository(db: db)

    lazy var createTransaction = CreateTransactionUseCase(transactions: transactionRepo)

    init(db: AppDatabase) {
        self.db = db
    }
}
