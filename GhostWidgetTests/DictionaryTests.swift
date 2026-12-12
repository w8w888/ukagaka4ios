import Testing
import Foundation
@testable import Ukagaka_Ghost_Widget

/// Filling in a line when it's shown: ${entry} words, $(? ...) picks, back-references and %variables
@MainActor
struct DictionaryTests {
    let dictionary = GhostDictionary(entries: [
        "fruit": ["apple", "pear"],
        "sakuraname": ["Mayura"],
        "keroname": ["Kero"],
        "greeting": ["Hello, ${fruit}"]
    ], ghostName: "Mayura")

    @Test func fillsInWordsWithTheirFirstValueWhenNotRandom() {
        #expect(dictionary.expand("I like ${fruit}.", userName: "Robert", random: false) == "I like apple.")
    }

    @Test func randomWordsComeFromTheEntry() {
        for _ in 0..<20 {
            #expect(["apple", "pear"].contains(dictionary.expand("${fruit}", userName: "Robert")))
        }
    }

    @Test func fillsInWordsInsideWords() {
        #expect(dictionary.expand("${greeting}!", userName: "Robert", random: false) == "Hello, apple!")
    }

    @Test func picksFromInlineChoices() {
        #expect(dictionary.expand("$(? red green blue)", userName: "Robert", random: false) == "red")
    }

    @Test func backReferenceRepeatsAWordAlreadyChosen() {
        let line = dictionary.expand("${fruit} and ${0} again", userName: "Robert")
        let first = line.components(separatedBy: " and ").first ?? ""
        #expect(line == "\(first) and \(first) again")
    }

    @Test func unknownEntriesBecomeEmpty() {
        #expect(dictionary.expand("[${nothing}]", userName: "Robert", random: false) == "[]")
    }

    @Test func namesFromEnvironmentVariables() {
        #expect(dictionary.expand("%selfname and %keroname", userName: "Robert", random: false) == "Mayura and Kero")
        #expect(dictionary.expand("Hi %username", userName: "Robert", random: false) == "Hi Robert")
    }

    @Test func friendNameIsAnotherInstalledGhost() {
        // The bundled ghosts come first, so the first friend that isn't Mayura is Mr. Beaver
        #expect(dictionary.expand("%friendname", userName: "Robert", random: false) == "Mr. Beaver")
        let beaver = GhostDictionary(entries: [:], ghostName: "Mr. Beaver")
        #expect(beaver.expand("%friendname", userName: "Robert", random: false) == "Nini-tan")
        for _ in 0..<20 {
            let friend = dictionary.expand("%friendname", userName: "Robert")
            #expect(friend != "Mayura" && GhostFactory.installedGhostNames().contains(friend))
        }
    }
}
