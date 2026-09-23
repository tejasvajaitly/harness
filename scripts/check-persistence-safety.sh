#!/bin/zsh
set -euo pipefail

repo_dir="${0:A:h:h}"

if grep -R -nE 'removeStoreFiles|destroyPersistentStore|try\? (modelContext|context)\.(fetch|save)' "$repo_dir/harness" --include='*.swift'; then
    print -u2 'Unsafe persistence fallback found.'
    exit 1
fi

if grep -R -nE 'DataOperationExecutor|LocalDataOperationToolHandler|HarnessToolExecutor|HarnessClientTools' \
    "$repo_dir/harness" --include='*.swift'; then
    print -u2 'Removed assistant data tools returned.'
    exit 1
fi

if grep -R -nE 'ToolApproval|needsApproval|tool-approval-request|suggest_next_set' "$repo_dir/harness" --include='*.swift'; then
    print -u2 'Obsolete generic tool approval or set mutation code returned.'
    exit 1
fi

if grep -R -nE 'topAttached|HarnessWorkoutContext|HarnessWorkoutCoachPrompt' \
    "$repo_dir/harness" --include='*.swift'; then
    print -u2 'Removed top workout layout or chat coaching context returned.'
    exit 1
fi

if grep -qE 'NSMicrophoneUsageDescription|NSPhotoLibraryUsageDescription|NSSpeechRecognitionUsageDescription' \
    "$repo_dir/harness/Info.plist"; then
    print -u2 'Unused privacy permission prompts returned.'
    exit 1
fi

if grep -nE 'Text\("(Swap|Later|Next exercise|Start|Skip)"\)|Button\("(Swap|Later|Next exercise|Start|Skip)"' \
    "$repo_dir/harness/Views/Session/HarnessActiveSessionBanner.swift"; then
    print -u2 'Sequential exercise controls returned to the active workout.'
    exit 1
fi

if ! grep -qF 'enum HarnessSchemaV1: VersionedSchema' "$repo_dir/harness/App/HarnessModelContainer.swift" ||
   ! grep -qF 'storeName(for: ownerID' "$repo_dir/harness/App/HarnessModelContainer.swift"; then
    print -u2 'Versioned, account-scoped SwiftData storage is missing.'
    exit 1
fi

DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" \
    xcodebuild -quiet \
    -project "$repo_dir/harness.xcodeproj" \
    -scheme harness \
    -sdk iphonesimulator \
    -destination 'generic/platform=iOS Simulator' \
    ONLY_ACTIVE_ARCH=YES \
    CODE_SIGNING_ALLOWED=NO \
    build

roundtrip_dir="$(mktemp -d)"
trap 'rm -rf -- "$roundtrip_dir"' EXIT
roundtrip_binary="$roundtrip_dir/harness-backup-roundtrip"
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" \
    xcrun swiftc -parse-as-library \
    "$repo_dir/harness/Models/Exercise.swift" \
    "$repo_dir/harness/Models/OnboardingState.swift" \
    "$repo_dir/harness/Models/WorkoutRoutineDay.swift" \
    "$repo_dir/harness/Models/WorkoutRoutineExercise.swift" \
    "$repo_dir/harness/Models/WorkoutSession.swift" \
    "$repo_dir/harness/Models/SessionExercise.swift" \
    "$repo_dir/harness/Models/WorkoutSet.swift" \
    "$repo_dir/harness/Support/HarnessBackup.swift" \
    "$repo_dir/scripts/check-backup-roundtrip.swift" \
    -o "$roundtrip_binary"
"$roundtrip_binary"

fluid_session_binary="$roundtrip_dir/harness-fluid-session"
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" \
    xcrun swiftc -parse-as-library \
    "$repo_dir/harness/Models/Exercise.swift" \
    "$repo_dir/harness/Models/WorkoutRoutineDay.swift" \
    "$repo_dir/harness/Models/WorkoutRoutineExercise.swift" \
    "$repo_dir/harness/Models/WorkoutSession.swift" \
    "$repo_dir/harness/Models/SessionExercise.swift" \
    "$repo_dir/harness/Models/WorkoutSet.swift" \
    "$repo_dir/harness/Support/HarnessWorkoutSessionLifecycle.swift" \
    "$repo_dir/scripts/check-fluid-session.swift" \
    -o "$fluid_session_binary"
"$fluid_session_binary"

account_isolation_binary="$roundtrip_dir/harness-account-isolation"
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" \
    xcrun swiftc -parse-as-library \
    "$repo_dir/harness/Models/Exercise.swift" \
    "$repo_dir/harness/Models/OnboardingState.swift" \
    "$repo_dir/harness/Models/WorkoutRoutineDay.swift" \
    "$repo_dir/harness/Models/WorkoutRoutineExercise.swift" \
    "$repo_dir/harness/Models/WorkoutSession.swift" \
    "$repo_dir/harness/Models/SessionExercise.swift" \
    "$repo_dir/harness/Models/WorkoutSet.swift" \
    "$repo_dir/harness/App/HarnessModelContainer.swift" \
    "$repo_dir/scripts/check-account-isolation.swift" \
    -o "$account_isolation_binary"
"$account_isolation_binary"

print 'Persistence safety check passed.'
