import Foundation
import Testing
@testable import LordMouseCore

@Test func aQuestionForWordsIsToldFromAChoice() {
    for q in ["Which task should I add to Claude? Tell me what it should say.", "It is ready. What should I say?", "What would you like me to write?", "What should the message say?", "What exact task should I type and send?",
              "What would you like to say?", "What do you want to say to Rowan?", "What would you like to add?", "What should I call it?", "What should the new task say?", "What should the title be?", "What message should I send?", "What’s the task?", "Which task should I add?"] {
        #expect(Recent.wantsWords(q, request: "do it"), "\(q)")
    }
    for q in ["Which profile should I use, Work or Home?", "Do you want me to open it?", "Which file should I open?", "Which message should I open?", "Which note should I delete?", "Which task should I mark as done, Buy milk or Call Rowan?",
              "Which note should I add it to?", "What should I open?", "Which message should I reply to?", "I typed the name. Which size?"] {
        #expect(!Recent.wantsWords(q, request: "do it"), "\(q)")
    }
    #expect(Recent.wantsWords("Which task?", request: "add this task to Claude") && !Recent.wantsWords("Which task?", request: "mark the task as done"))
}

@Test func wantedWordsLastAsLongAsTheQuestion() {
    var r = Recent(); let now = Date()
    #expect(r.wantedWords(now) == nil)
    r.add(.init(request: "add a task", app: "Things", outcomes: [.worked("Opened Things"), .answer("Which task should I add?")], end: .waiting, ai: "claude"), now: now)
    #expect(r.wantedWords(now)?.question == "Which task should I add?" && r.wantedWords(now)?.task == "add a task")
    #expect(r.wantedWords(now.addingTimeInterval(16 * 60)) == nil)
    r.add(.init(request: "pause the music", app: "Things", outcomes: [.worked("Typed it")], end: .done, ai: "claude", continues: true), now: now)
    #expect(r.wantedWords(now) == nil)
    r.add(.init(request: "open a file", app: "Things", outcomes: [.answer("Which file should I open?")], end: .waiting, ai: "claude"), now: now)
    #expect(r.wantedWords(now) == nil)
}
@Test func theAIIsToldThatTheyAreTheWords() {
    let t = Agent.whatItAnswers("pause the music", wanted: ("add a task", "Which task should I add?"))
    #expect(t.contains("Now you have the words: “pause the music”") && t.contains("add a task"))
    #expect(Agent.whatItAnswers("Work", wanted: nil).hasPrefix("(Go on with the task you asked about"))
}
