import SwiftData
import XCTest
@testable import FoodLens

@MainActor
final class OnboardingFlowTests: XCTestCase {
    func testCompletedOnboardingSavesProfileGoalAndSettings() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let model = validViewModel(repository: repository)

        XCTAssertTrue(model.performPrimaryAction())
        XCTAssertTrue(model.performPrimaryAction())
        XCTAssertTrue(model.performPrimaryAction())
        XCTAssertTrue(model.performPrimaryAction())
        XCTAssertEqual(model.step, .summary)
        XCTAssertTrue(model.performPrimaryAction())

        XCTAssertEqual(try repository.fetchUserProfile()?.birthYear, 1992)
        XCTAssertEqual(try repository.fetchCurrentGoal(on: .distantFuture)?.formula, .mifflinStJeor)
        XCTAssertEqual(try repository.fetchAppSettings()?.isOnboardingComplete, true)
    }

    func testSkipSavesCompletionWithoutInventingProfileOrGoal() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let model = OnboardingViewModel(repository: repository)

        XCTAssertTrue(model.skipOnboarding())
        XCTAssertEqual(try repository.fetchAppSettings()?.isOnboardingComplete, true)
        XCTAssertNil(try repository.fetchUserProfile())
        XCTAssertNil(try repository.fetchCurrentGoal(on: .distantFuture))
    }

    func testIncompleteProfileCannotSaveOrCreateFallbackGoal() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let model = OnboardingViewModel(repository: repository)

        XCTAssertTrue(model.performPrimaryAction())
        XCTAssertFalse(model.performPrimaryAction())
        XCTAssertNil(try repository.fetchUserProfile())
        XCTAssertNil(try repository.fetchCurrentGoal(on: .distantFuture))
        XCTAssertNil(try repository.fetchAppSettings())
    }

    func testRelaunchReadsCompletionAndRootDestination() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FoodLensOnboarding-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FoodLens.store")

        try writeSkippedOnboarding(to: storeURL)

        let reopened = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: reopened.mainContext)
        let settings = try repository.fetchAppSettings()
        XCTAssertEqual(AppLaunchDestination.resolve(settings: settings), .mainTabs)
    }

    private func validViewModel(repository: SwiftDataRepository) -> OnboardingViewModel {
        let model = OnboardingViewModel(repository: repository)
        model.calculationBasis = .female
        model.birthYearText = "1992"
        model.heightText = "165"
        model.weightText = "58"
        return model
    }

    private func writeSkippedOnboarding(to storeURL: URL) throws {
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        try repository.skipOnboarding()
    }
}
