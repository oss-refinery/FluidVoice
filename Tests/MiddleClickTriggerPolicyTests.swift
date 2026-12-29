@main
enum MiddleClickTriggerPolicyTests {
    static func main() {
        // The middle button is the trigger; other buttons are not.
        precondition(MiddleClickTriggerPolicy.shouldTrigger(mouseButton: 2))
        precondition(!MiddleClickTriggerPolicy.shouldTrigger(mouseButton: 0))
        precondition(!MiddleClickTriggerPolicy.shouldTrigger(mouseButton: 1))
        precondition(!MiddleClickTriggerPolicy.shouldTrigger(mouseButton: 3))
        precondition(!MiddleClickTriggerPolicy.shouldTrigger(mouseButton: -1))

        // Enabling the feature adds the middle button to the monitored set.
        precondition(MiddleClickTriggerPolicy.monitoredButtons([], middleClickEnabled: true) == [2])
        precondition(MiddleClickTriggerPolicy.monitoredButtons([0, 1], middleClickEnabled: true) == [0, 1, 2])

        // Disabling it leaves the bound buttons untouched.
        precondition(MiddleClickTriggerPolicy.monitoredButtons([], middleClickEnabled: false).isEmpty)
        precondition(MiddleClickTriggerPolicy.monitoredButtons([0, 1], middleClickEnabled: false) == [0, 1])

        // A middle button already bound by a shortcut is not duplicated.
        precondition(MiddleClickTriggerPolicy.monitoredButtons([2], middleClickEnabled: true) == [2])
        precondition(MiddleClickTriggerPolicy.monitoredButtons([2], middleClickEnabled: false) == [2])
    }
}
