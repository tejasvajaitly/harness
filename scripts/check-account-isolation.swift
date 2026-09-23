import Foundation

@main
struct AccountIsolationCheck {
    static func main() {
        let first = HarnessModelContainer.storeName(for: "user-a")
        let repeated = HarnessModelContainer.storeName(for: "user-a")
        let second = HarnessModelContainer.storeName(for: "user-b")
        precondition(first == repeated)
        precondition(first != second)
        precondition(!first.contains("user-a"))
        print("Account store isolation check passed.")
    }
}
