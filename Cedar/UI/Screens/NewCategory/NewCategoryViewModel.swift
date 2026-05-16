import SwiftUI

// MARK: - NewCategoryViewModel
// Owns CreateCategoryUseCase and UpdateCategoryUseCase. Used as a sheet for both
// create and edit flows — sets didSave = true on success.

@Observable
final class NewCategoryViewModel {

    enum Mode: Equatable {
        case create
        case edit(categoryId: UUID)
    }

    // MARK: - Form state

    var name: String = ""
    var selectedColor: String = "indigo"
    var selectedIcon: String = "tag.fill"
    var selectedKind: CategoryKind = .expense

    // MARK: - Mode

    var mode: Mode = .create

    var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var headerTitle: String { isEditing ? "Edit Category" : "New Category" }
    var saveButtonLabel: String {
        if isSaving { return "Saving..." }
        return isEditing ? "Save Changes" : "Save Category"
    }

    // MARK: - UI state

    var isSaving = false
    var errorMessage: String? = nil
    var didSave = false

    // MARK: - Picker data

    static let availableColors: [(value: String, label: String)] = [
        ("indigo", "Indigo"), ("blue", "Blue"), ("teal", "Teal"), ("cyan", "Cyan"),
        ("green", "Green"), ("mint", "Mint"), ("emerald", "Emerald"), ("yellow", "Yellow"),
        ("orange", "Orange"), ("red", "Red"), ("pink", "Pink"), ("purple", "Purple"),
        ("brown", "Brown"), ("gray", "Gray"),
    ]

    static let availableIcons: [String] = [
        "house.fill", "cart.fill", "fork.knife", "car.fill", "cross.fill",
        "tv.fill", "bag.fill", "sparkles", "airplane", "bolt.fill",
        "book.fill", "banknote.fill", "dollarsign.circle.fill", "square.grid.2x2.fill",
        "tag.fill", "heart.fill", "star.fill", "gift.fill", "gamecontroller.fill",
        "music.note", "camera.fill", "figure.walk", "dumbbell.fill", "leaf.fill",
        "pawprint.fill", "wrench.fill", "paintbrush.fill", "briefcase.fill", "graduationcap.fill",
    ]

    // MARK: - Use Cases

    private let createCategoryUseCase: CreateCategoryUseCase
    private let updateCategoryUseCase: UpdateCategoryUseCase

    // MARK: - Init

    init(container: DependencyContainer) {
        self.createCategoryUseCase = container.createCategory
        self.updateCategoryUseCase = container.updateCategory
    }

    convenience init(container: DependencyContainer, editing category: Category) {
        self.init(container: container)
        self.mode = .edit(categoryId: category.id)
        self.name = category.name
        self.selectedColor = category.color
        self.selectedIcon = category.icon
        self.selectedKind = category.kind
    }

    // MARK: - Save

    @MainActor
    func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Category name is required."
            return
        }
        isSaving = true
        errorMessage = nil
        do {
            switch mode {
            case .create:
                _ = try createCategoryUseCase.execute(.init(
                    name: trimmedName,
                    color: selectedColor,
                    icon: selectedIcon,
                    parentCategoryId: nil,
                    kind: selectedKind
                ))
            case .edit(let id):
                _ = try updateCategoryUseCase.execute(.init(
                    id: id,
                    name: trimmedName,
                    color: selectedColor,
                    icon: selectedIcon,
                    kind: selectedKind
                ))
            }
            didSave = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    // MARK: - Reset

    @MainActor
    func reset() {
        name = ""
        selectedColor = "indigo"
        selectedIcon = "tag.fill"
        isSaving = false
        errorMessage = nil
        didSave = false
        mode = .create
    }
}

// MARK: - Preview support

extension NewCategoryViewModel {
    static var preview: NewCategoryViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        return NewCategoryViewModel(container: container)
    }
}
