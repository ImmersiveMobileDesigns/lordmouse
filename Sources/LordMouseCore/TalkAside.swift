import Foundation

/// The no to "Was that for me?" while a task runs. The task has no part in that question, so neither a "no" nor a "never mind" ends it then.
/// "Stop", "cancel" and "don't do it" are about the task, as ever.
extension Talk {
    private static let letsBe: Set<String> = ["never mind", "nevermind", "never mind that", "never mind it", "never mind me", "dont mind me", "dont mind that", "dont worry", "dont worry about it", "ignore that", "ignore it", "ignore this", "ignore me",
        "forget it", "forget that", "forget about it", "forget about that", "forget what i said", "forget i said that", "leave it", "leave that", "leave it alone", "drop it", "drop that", "scratch that", "skip it", "nothing", "its nothing", "it was nothing",
        "nothing important", "nothing for you", "it doesnt matter", "that doesnt matter", "doesnt matter", "i changed my mind", "ive changed my mind", "changed my mind", "not to you", "not now", "i wasnt", "i didnt", "i didnt mean you", "i didnt mean that",
        "i didnt say that", "i didnt say anything", "i wasnt talking to you", "that was the tv", "it was the tv", "that was the radio", "that wasnt me", "that was someone else", "that was somebody else"]
    /// Whether it only says not to mind the words before it. Not "cancel that" and "don't do that".
    public static func letsItBe(_ said: String) -> Bool { isBare(letsBe, key(once(said))) }

    /// Whether words forbid what is being done: "don't", "no, don't do it", "wait, no!"
    public static func holdsOff(_ said: String) -> Bool {
        func forbids(_ s: String) -> Bool {
            var n = key(once(s))
            while n.hasPrefix("no ") { n = String(n.dropFirst(3)) }
            return isBare(["dont", "do not", "dont do it", "dont do that", "dont do this", "do not do it", "do not do that", "do not do this", "dont you dare", "dont do that please"], n)
        }
        let p = parts(said)
        return forbids(said) || (p.count > 1 && p.dropLast().allSatisfy(isNo) && forbids(p[p.count - 1])) || afterWait(said).map { isNo($0) || forbids($0) } ?? false
    }

    private static let adding: Set<String> = ["its fine", "that is fine", "thats fine", "im fine", "its ok", "its okay", "thats ok", "thats okay", "all good", "its all good", "thanks", "thank you", "sorry", "keep going", "keep on", "carry on", "go on", "go on as before", "just carry on", "just keep going", "you carry on"]
    /// The no to that question which words begin with: what is left of them for the task, or "" when that was all. "Cancel the task." of "No,
    /// that was for Rosa. Cancel the task." Nil when they are no answer to it.
    public static func turnsAway(_ said: String) -> String? {
        if holdsOff(said) { return nil }
        func away(_ s: String) -> Bool { !holdsOff(s) && (letsItBe(s) || (wasForMe(s) == false && !saysStop(s))) }
        func adds(_ s: String) -> Bool { adding.contains(key(s)) || isResume(s) }
        let c = Array(said)
        var to = 0, found = false
        for p in pieces(c) {
            let n = key(p.text), rest = n.hasPrefix("no ") ? String(n.dropFirst(3)) : nil
            // "Oh, never mind."
            if !found, ["oh", "um", "uh", "ok", "okay", "well", "sorry", "ah", "hey"].contains(n) { continue }
            if away(p.text) || rest.map({ away($0) || adds($0) }) == true { found = true } else if !found || !adds(p.text) { break }
            to = p.to
        }
        return found ? String(c[to...]).trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }
    /// Whether a no to that question also says that the task may go on: "No, carry on."
    public static func saysGoOn(_ said: String) -> Bool { parts(said).contains { p in let n = key(p), r = n.hasPrefix("no ") ? String(n.dropFirst(3)) : n; return isResume(r) || ["keep going", "carry on", "go on", "just carry on", "just keep going"].contains(r) } }
    /// Whether it can be about what LordMouse is doing as well: "not that", "skip it". Once the question has gone, these are for the task.
    public static func corrects(_ said: String) -> Bool {
        isBare(["not that", "not this", "not that one", "not this one", "not there", "skip it", "skip that", "skip this", "skip this one", "skip that one", "drop it", "drop that", "leave it", "leave that", "leave it alone", "scratch that", "forget that"], key(once(said)))
    }
    /// Whether what comes after that "wait" is against something too: "Wait, not that one", "Wait, don't send it".
    public static func waitsAndRefuses(_ said: String) -> Bool { afterWait(said).map { isNo($0) || refuses($0) || notToDo($0) || Meant.turnsDown($0) } ?? false }
}
