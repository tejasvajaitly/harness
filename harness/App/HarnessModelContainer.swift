import CryptoKit
import Foundation
import SwiftData

enum HarnessSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static let models: [any PersistentModel.Type] = [
        Exercise.self,
        OnboardingState.self,
        WorkoutRoutineDay.self,
        WorkoutRoutineExercise.self,
        WorkoutSession.self,
        SessionExercise.self,
        WorkoutSet.self,
    ]
}

enum HarnessMigrationPlan: SchemaMigrationPlan {
    static let schemas: [any VersionedSchema.Type] = [HarnessSchemaV1.self]
    static let stages: [MigrationStage] = []
}

enum HarnessModelContainer {
    static let schema = Schema(versionedSchema: HarnessSchemaV1.self)

    static func make(ownerID: String? = nil, inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            inMemory ? "HarnessPreview" : storeName(for: ownerID ?? "local"),
            schema: schema,
            isStoredInMemoryOnly: inMemory
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: HarnessMigrationPlan.self,
            configurations: [configuration]
        )
    }

    static func storeName(for ownerID: String) -> String {
        let digest = SHA256.hash(data: Data(ownerID.utf8))
        return "HarnessStore-\(digest.prefix(12).map { String(format: "%02x", $0) }.joined())"
    }
}
