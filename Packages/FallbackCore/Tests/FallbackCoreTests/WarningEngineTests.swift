import Foundation
import Testing
@testable import FallbackCore

/// PRD 8.1 to 8.4, using the files in ~/FallbackTest (README dates: v3 5 Nov … v5 18 Nov).
struct WarningEngineTests {
    let now = Date(timeIntervalSince1970: 1_795_000_000)
    let day: TimeInterval = 86_400

    func date(_ daysAgo: Double) -> Date { now - daysAgo * day }

    /// The Resume family as Fallback stores it, seen from the picked file.
    func resumeFamily(picked: String) -> [FamilyFile] {
        let all = [
            FamilyFile(id: 1, name: "resume_v3.pdf", editedAt: date(13), versionNumber: 1),
            FamilyFile(id: 2, name: "final.pdf", editedAt: date(8), versionNumber: 2),
            FamilyFile(id: 3, name: "resume_v5.pdf", editedAt: date(0.5), versionNumber: 5),
            FamilyFile(id: 4, name: "Resume_Razorpay.pdf", editedAt: date(2), isVariant: true),
            FamilyFile(id: 5, name: "Resume_Emergent.pdf", editedAt: date(1), isVariant: true),
        ]
        guard let me = all.first(where: { $0.name == picked }) else { return [] }
        return all.filter { $0.id != me.id }.map { other in
            var other = other
            other.relationToPicked = (me.isVariant || other.isVariant) ? .variant : .version
            if other.name == "final.pdf" && me.name == "resume_v3.pdf" { other.relationToPicked = .unclear }
            return other
        }
    }

    func input(_ name: String, sha: String? = nil, edited: Date? = nil, family: Int64? = 10, version: Int? = nil,
               variant: Bool = false, exportOf: Int64? = nil, members: [FamilyFile]? = nil,
               to destination: (key: String, label: String, text: String) = ("lever:northwind", "Northwind", "jobs.lever.co Apply Product Manager"),
               identified: Bool = true, past: [PastSend] = [], known: [String: Int64] = [:],
               sensitivity: Sensitivity = .balanced, familyMuted: Bool = false, destinationMuted: Bool = false,
               recent: [ShownCard] = []) -> WarningInput {
        let members = members ?? resumeFamily(picked: name)
        let mine = [
            "resume_v3.pdf": (1, 13.0, 1), "final.pdf": (2, 8, 2), "resume_v5.pdf": (3, 0.5, 5),
            "Resume_Razorpay.pdf": (4, 2, 0), "Resume_Emergent.pdf": (5, 1, 0),
        ][name]
        return WarningInput(sendID: 100, fileID: mine.map { Int64($0.0) } ?? 50, fileName: name, sha256: sha ?? "sha-\(name)",
                            editedAt: edited ?? mine.map { date($0.1) }, familyID: family,
                            versionNumber: version ?? mine.flatMap { $0.2 == 0 ? nil : $0.2 }, isVariant: variant,
                            exportOfID: exportOf, family: members, destinationID: 7, destinationKey: destination.key,
                            destinationLabel: destination.label, destinationText: destination.text,
                            destinationIdentified: identified, pastSends: past, knownOrganisations: known,
                            sensitivity: sensitivity, familyMuted: familyMuted, destinationMuted: destinationMuted,
                            recentCards: recent, now: now)
    }

    func past(_ name: String, to key: String = "lever:northwind", daysAgo: Double = 3, file: Int64? = nil, family: Int64? = 10) -> PastSend {
        PastSend(sendID: Int64(name.count), fileID: file, fileName: name, sha256: "sha-\(name)", familyID: family,
                 destinationKey: key, sentAt: date(daysAgo))
    }

    // MARK: W1

    @Test func w1_v3PickedWhileV5Exists() {
        let result = WarningEngine.evaluate(input("resume_v3.pdf"))
        #expect(result.card?.rule == .w1)
        #expect(result.card?.otherFile?.name == "resume_v5.pdf") // names the newest, not final.pdf
    }

    @Test func w1_newestPickedIsQuiet() {
        #expect(WarningEngine.evaluate(input("resume_v5.pdf")).fired.isEmpty)
    }

    @Test func w1_neverForATailoredVariant_softerInstead() {
        // Sent to Razorpay itself, so the name matches the place (P-2 stays quiet).
        let razorpay = ("lever:razorpay", "Razorpay", "jobs.lever.co Apply")
        let result = WarningEngine.evaluate(input("Resume_Razorpay.pdf", variant: true, to: razorpay))
        #expect(!result.fired.contains { $0.rule == .w1 })
        #expect(result.card?.rule == .softer)
        #expect(result.card?.otherFile?.name == "resume_v5.pdf") // the most recently changed relative
    }

    /// The same Razorpay resume going to Northwind: P-2's "Check the recipient" comes first, the softer check under "more".
    @Test func tailoredForOneCompany_sentToAnother_p2BeforeSofter() {
        let result = WarningEngine.evaluate(input("Resume_Razorpay.pdf", variant: true))
        #expect(result.card?.rule == .w4 && result.card?.token == "Razorpay")
        #expect(result.fired.contains { $0.rule == .softer })
    }

    @Test func w1_onlyComparesTheSameFormat() {
        let members = [FamilyFile(id: 2, name: "Proposal.docx", editedAt: date(1), versionNumber: 2, relationToPicked: .version)]
        let result = WarningEngine.evaluate(input("Proposal.pdf", edited: date(1), version: 1, members: members))
        #expect(!result.fired.contains { $0.rule == .w1 })
    }

    @Test func softer_isLedgerOnlyWhenTheOtherFileIsOld() {
        let members = [FamilyFile(id: 2, name: "plan b.pdf", editedAt: date(20), relationToPicked: .unclear)]
        let result = WarningEngine.evaluate(input("plan a.pdf", edited: date(30), version: 1, members: members))
        #expect(result.fired.map(\.rule) == [.softer])
        #expect(result.card == nil) // changed more than 7 days ago
    }

    @Test func softer_notBetweenVariantsForDifferentCompanies() {
        let members = [FamilyFile(id: 2, name: "Anshuraj_Baruah_Razorpay_Resume.pdf", editedAt: date(1), isVariant: true, relationToPicked: .variant),
                       FamilyFile(id: 3, name: "Anshuraj_Baruah_TwinCafe_Resume.pdf", editedAt: date(0.5), isVariant: true, relationToPicked: .variant)]
        let result = WarningEngine.evaluate(input("Anshuraj_Baruah_Zinier_Resume.pdf", edited: date(10), version: nil, variant: true, members: members))
        #expect(!result.fired.contains { $0.rule == .softer || $0.rule == .w1 })
    }

    @Test func softer_stillBetweenAVariantAndItsMainLine() {
        let members = [FamilyFile(id: 2, name: "Resume.pdf", editedAt: date(1), versionNumber: 1, relationToPicked: .variant)]
        let result = WarningEngine.evaluate(input("Resume_Razorpay.pdf", edited: date(10), version: nil, variant: true, members: members,
                                                  to: ("lever:razorpay", "Razorpay", "jobs.lever.co Apply")))
        #expect(result.card?.rule == .softer)
        #expect(result.card?.otherFile?.name == "Resume.pdf")
    }

    @Test func softer_draftAndFinalAreNotOrganisations() {
        let members = [FamilyFile(id: 2, name: "Proposal_draft.pdf", editedAt: date(1), relationToPicked: .unclear)]
        let result = WarningEngine.evaluate(input("Proposal_final.pdf", edited: date(10), version: 1, members: members))
        #expect(result.card?.rule == .softer)
    }

    // MARK: W2

    @Test func w2_sameFileSameDestinationTwice() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("resume_v5.pdf", file: 3)], sensitivity: .strict))
        #expect(result.card?.rule == .w2)
    }

    @Test func w2_isLedgerOnlyInBalanced() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("resume_v5.pdf", file: 3)]))
        #expect(result.fired.map(\.rule) == [.w2])
        #expect(result.card == nil)
    }

    @Test func w2_notAfter90Days() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("resume_v5.pdf", daysAgo: 91, file: 3)]))
        #expect(result.fired.isEmpty)
    }

    @Test func w2_notForADifferentDestination() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("resume_v5.pdf", to: "workday:razorpay", file: 3)]))
        #expect(result.fired.isEmpty)
    }

    // MARK: W3

    @Test func w3_v3ThenV5ToTheSamePlace() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("resume_v3.pdf", file: 1)], sensitivity: .strict))
        #expect(result.card?.rule == .w3)
        #expect(result.card?.previousSend?.fileName == "resume_v3.pdf")
    }

    @Test func w3_isLedgerOnlyInBalanced() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("resume_v3.pdf", file: 1)]))
        #expect(result.fired.map(\.rule) == [.w3] && result.card == nil)
    }

    /// The case W3 is named for: the same file (same row, FR-17), edited, then sent to the same place again.
    @Test func w3_sameFileEditedAndResent() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", sha: "sha-after-edit", past: [past("resume_v5.pdf", file: 3)], sensitivity: .strict))
        #expect(result.card?.rule == .w3)
        #expect(result.card?.previousSend?.fileName == "resume_v5.pdf")
        #expect(!result.fired.contains { $0.rule == .w2 })
    }

    @Test func w3_sameFileEditedRenamedAndResent() {
        let result = WarningEngine.evaluate(input("resume_final.pdf", past: [past("resume_draft.pdf", file: 50)], sensitivity: .strict))
        #expect(result.card?.rule == .w3)
        #expect(result.card?.previousSend?.fileName == "resume_draft.pdf")
    }

    @Test func w3_unchangedFileResent_isW2Only() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("resume_v5.pdf", file: 3)], sensitivity: .strict))
        #expect(result.fired.map(\.rule) == [.w2])
    }

    @Test func w3_notForAnotherDocument() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("invoice.pdf", file: 9, family: 99)], sensitivity: .strict))
        #expect(result.fired.isEmpty)
    }

    // MARK: W4 (PRD 8.4)

    let acme = (key: "domain:globex.com", label: "Globex", text: "careers.globex.com Apply")

    func proposalAcme(to destination: (key: String, label: String, text: String), identified: Bool = true,
                      known: [String: Int64] = ["Acme": 3, "Globex": 7]) -> WarningInput {
        input("Proposal_Acme.pdf", edited: date(4), family: 20, version: 1, members: [], to: destination,
              identified: identified, known: known)
    }

    @Test func w4_acmeFileToGlobex() {
        let result = WarningEngine.evaluate(proposalAcme(to: acme))
        #expect(result.card?.rule == .w4)
        #expect(result.card?.token == "Acme" && result.card?.tokenDestinationID == 3)
    }

    @Test func w4_acmeFileToAcmeIsFine() {
        #expect(WarningEngine.evaluate(proposalAcme(to: ("domain:acme.com", "Acme", "acme.com Upload"))).fired.isEmpty)
    }

    @Test func w4_matchesTheDomainOrPageTitleToo() {
        // Label renamed by the user, but the page is still Acme's.
        #expect(WarningEngine.evaluate(proposalAcme(to: ("domain:acme.co.in", "Big client", "careers.acme.co.in"))).fired.isEmpty)
    }

    @Test func w4_unknownOrganisationNeverFires() {
        #expect(WarningEngine.evaluate(proposalAcme(to: acme, known: ["Globex": 7])).fired.isEmpty)
    }

    /// Unknown destination: still names the company the file is for, but doesn't claim it's the wrong place.
    @Test func w4_unidentifiedDestination_asksToCheck() {
        let card = WarningEngine.evaluate(proposalAcme(to: ("gmail", "Gmail", "mail.google.com"), identified: false)).card
        #expect(card?.rule == .w4 && card?.unidentified == true && card?.token == "Acme")
    }

    /// Live bug, 22 Nov 2026: Anshuraj_Baruah_HumynLabs_Resume.pdf went to lyzr.ai with no warning after an earlier
    /// send to humynlabs.ai. The file's "HumynLabs" was split into humyn + labs and never matched "humynlabs".
    @Test func w4_runTogetherNameMatchesAKnownDomain() {
        let i = input("Anshuraj_Baruah_HumynLabs_Resume.pdf", members: [], to: ("domain:lyzr.ai", "lyzr.ai", "careers.lyzr.ai Associate Project Manager"),
                      known: ["humynlabs.ai": 32, "lyzr.ai": 33])
        let card = WarningEngine.evaluate(i).card
        #expect(card?.rule == .w4 && card?.unfamiliar == false && card?.unidentified == false)
        #expect(card?.token == "HumynLabs" && card?.tokenDestinationID == 32)
    }

    @Test func w4_runTogetherName_quietAtItsOwnSite() {
        let i = input("Anshuraj_Baruah_HumynLabs_Resume.pdf", members: [], to: ("domain:humynlabs.ai", "humynlabs.ai", "humynlabs.ai Careers"),
                      known: ["humynlabs.ai": 32])
        #expect(!WarningEngine.evaluate(i).fired.contains { $0.rule == .w4 })
    }

    @Test func w4_ignoresShortAndCommonWords() {
        #expect(WarningEngine.nameTokens("Final_CV_for_Acme_Proposal.pdf").map(\.word) == ["acme"])
        #expect(WarningEngine.nameTokens("AcmeProposal.pdf").map(\.word) == ["acmeproposal", "acme"]) // whole, then parts
    }

    @Test func w4_normalisesLabels() {
        #expect(WarningEngine.organisationKey("acme.co.in") == "acme")
        #expect(WarningEngine.organisationKey("#globex") == "globex")
        #expect(WarningEngine.organisationKey("Meera Iyer") == nil)
        #expect(WarningEngine.organisationKey("CV") == nil)
    }

    // MARK: P-2, a company Fallback hasn't seen yet

    func firstApplication(_ name: String, to destination: (key: String, label: String, text: String) = ("email:palmonas.com", "Palmonas", "mail.google.com Inbox - Gmail"),
                          identified: Bool = true, sensitivity: Sensitivity = .balanced, notCompanies: Set<String> = []) -> WarningResult {
        var i = input(name, members: [], to: destination, identified: identified, sensitivity: sensitivity)
        i.ownNames = ["anshuraj", "baruah"]
        i.notOrganisations = notCompanies
        return WarningEngine.evaluate(i)
    }

    @Test func p2_coverLetterForZampSentToPalmonas() {
        let card = firstApplication("Anshuraj_Baruah_Cover_Letter_Zamp.pdf").card
        #expect(card?.rule == .w4 && card?.unfamiliar == true)
        #expect(card?.token == "Zamp")
    }

    @Test func p2_resumeTailoredForZinier_camelCaseStaysOneName() {
        #expect(firstApplication("Anshuraj_Baruah_Zinier_Resume.pdf").card?.token == "Zinier")
        #expect(firstApplication("Anshuraj_Baruah_TwinCafe_Resume.pdf").card?.token == "TwinCafe")
    }

    @Test func p2_quietWhenTheDestinationIsThatCompany() {
        #expect(firstApplication("Cover_Letter_Palmonas.pdf").fired.isEmpty)
    }

    @Test(arguments: ["Anshuraj_Baruah_Resume.pdf",           // own name
                      "Master_Resume.pdf",                    // a dictionary word
                      "Fallback_Teaser_Zamp.mp4",             // not next to a document word
                      "Resume_final.pdf"])                    // a common word
    func p2_neverForTheseNames(name: String) {
        #expect(!firstApplication(name).fired.contains { $0.rule == .w4 })
    }

    @Test func p2_unidentifiedDestination_stillAsksToCheck() {
        let card = firstApplication("Cover_Letter_Zamp.pdf", to: ("gmail", "Gmail", "mail.google.com"), identified: false).card
        #expect(card?.rule == .w4 && card?.unfamiliar == true && card?.unidentified == true && card?.token == "Zamp")
    }

    @Test func p2_unknownPageWhoseTitleNamesTheCompany_staysQuiet() {
        let page = ("window:com.google.chrome:zamp careers", "Unlabelled", "Zamp Careers - Google Chrome")
        #expect(firstApplication("Cover_Letter_Zamp.pdf", to: page, identified: false).fired.isEmpty)
    }

    @Test func p2_dictionaryWordRightAfterYourName_counts() {
        #expect(firstApplication("Anshuraj_Baruah_Origin_Resume.pdf").card?.token == "Origin")
    }

    @Test func unidentified_isLedgerOnlyInQuiet() {
        let quiet = firstApplication("Cover_Letter_Zamp.pdf", to: ("gmail", "Gmail", "mail.google.com"), identified: false, sensitivity: .quiet)
        #expect(quiet.fired.first?.rule == .w4 && quiet.card == nil)
    }

    @Test func p2_notACompanyNameIsRemembered() {
        #expect(!firstApplication("Master_Resume_XYZ.pdf", notCompanies: ["xyz"]).fired.contains { $0.rule == .w4 })
        #expect(firstApplication("Master_Resume_XYZ.pdf").card?.token == "XYZ")
    }

    @Test func p2_ledgerOnlyInQuiet_knownCompaniesStillCardInQuiet() {
        let quiet = firstApplication("Cover_Letter_Zamp.pdf", sensitivity: .quiet)
        #expect(quiet.fired.first?.rule == .w4 && quiet.card == nil)
        #expect(quiet.detail(for: quiet.fired[0]) == "Not shown on Quiet")
        var known = input("Proposal_Acme.pdf", members: [], known: ["Acme": 1], sensitivity: .quiet)
        known.ownNames = []
        #expect(WarningEngine.evaluate(known).card?.rule == .w4)
    }

    // MARK: W5

    func proposalFamily(docxEdited: Double) -> [FamilyFile] {
        [FamilyFile(id: 8, name: "Proposal_Acme.docx", editedAt: date(docxEdited), versionNumber: 1, relationToPicked: .export)]
    }

    @Test func w5_docxEditedAfterThePdf() {
        let result = WarningEngine.evaluate(input("Proposal_Acme.pdf", edited: date(4), family: 20, version: 1, exportOf: 8,
                                                  members: proposalFamily(docxEdited: 0)))
        #expect(result.card?.rule == .w5)
        #expect(result.card?.otherFile?.name == "Proposal_Acme.docx")
    }

    @Test func w5_quietWhenThePdfIsNewer() {
        let result = WarningEngine.evaluate(input("Proposal_Acme.pdf", edited: date(0), family: 20, version: 1, exportOf: 8,
                                                  members: proposalFamily(docxEdited: 4)))
        #expect(result.fired.isEmpty)
    }

    @Test func w5_onlyForPDFs() {
        let members = [FamilyFile(id: 9, name: "Proposal_Acme.pdf", editedAt: date(0), versionNumber: 1, relationToPicked: .export)]
        let result = WarningEngine.evaluate(input("Proposal_Acme.docx", edited: date(4), family: 20, version: 1, members: members))
        #expect(result.fired.isEmpty)
    }

    // MARK: FR-37 destination unknown

    func unknown(_ name: String, sensitivity: Sensitivity = .balanced, ask: Bool = true, muted: Bool = false) -> WarningInput {
        var value = input(name, to: ("window:com.google.Chrome:upload", "Unlabelled", " Upload"), identified: false,
                          sensitivity: sensitivity, familyMuted: muted)
        value.askForLabel = ask
        return value
    }

    @Test func unknown_asksWhenNothingElseFires() {
        let result = WarningEngine.evaluate(unknown("resume_v5.pdf"))
        #expect(result.card?.rule == .unknownDestination)
        #expect(!WarningRule.unknownDestination.isWarning) // neutral, never Tangerine
    }

    @Test func unknown_neverAboveARealWarning() {
        let result = WarningEngine.evaluate(unknown("resume_v3.pdf"))
        #expect(result.card?.rule == .w1)
        #expect(result.fired.last?.rule == .unknownDestination) // kept for the Ledger
    }

    @Test func unknown_staysInTheLedgerWhenAWarningFiresButIsLedgerOnly() {
        // The softer check fires but is Ledger only (the other version changed weeks ago).
        var value = unknown("plan a.pdf")
        value.editedAt = date(30); value.versionNumber = 1
        value.family = [FamilyFile(id: 2, name: "plan b.pdf", editedAt: date(20), relationToPicked: .unclear)]
        let result = WarningEngine.evaluate(value)
        #expect(result.fired.map(\.rule) == [.softer, .unknownDestination])
        #expect(result.card == nil)
    }

    @Test func unknown_isLedgerOnlyInQuiet() {
        let result = WarningEngine.evaluate(unknown("resume_v5.pdf", sensitivity: .quiet))
        #expect(result.fired.map(\.rule) == [.unknownDestination] && result.card == nil)
    }

    @Test func unknown_showsInStrict() {
        #expect(WarningEngine.evaluate(unknown("resume_v5.pdf", sensitivity: .strict)).card?.rule == .unknownDestination)
    }

    @Test func unknown_notAskedTwice() {
        #expect(WarningEngine.evaluate(unknown("resume_v5.pdf", ask: false)).fired.isEmpty)
    }

    @Test func unknown_stillAskedForAMutedDocument() {
        // Muting silences warnings; the label question isn't one.
        #expect(WarningEngine.evaluate(unknown("resume_v3.pdf", muted: true)).card?.rule == .unknownDestination)
    }

    // MARK: FR-27 saves

    @Test func save_differentFileSameDocumentWithin2Minutes() {
        #expect(WarningEngine.isSave(card: (10, 1, now), pick: (10, 3, now + 40)))
    }

    @Test func save_notTheSameFileAgain() {
        #expect(!WarningEngine.isSave(card: (10, 1, now), pick: (10, 1, now + 40)))
    }

    @Test func save_notAfter2Minutes() {
        #expect(!WarningEngine.isSave(card: (10, 1, now), pick: (10, 3, now + 121)))
    }

    @Test func save_notAnotherDocument() {
        #expect(!WarningEngine.isSave(card: (10, 1, now), pick: (11, 3, now + 30)))
    }

    // MARK: PRD 8.2 rules about rules

    @Test func precedence_w4BeatsW5_andTheRestGoUnderMore() {
        var both = input("Proposal_Acme.pdf", edited: date(4), family: 20, version: 1, exportOf: 8,
                         members: proposalFamily(docxEdited: 0), to: acme, known: ["Acme": 3])
        both.pastSends = [past("Proposal_Globex.pdf", to: acme.key, file: 11, family: 20)]
        both.sensitivity = .strict
        let result = WarningEngine.evaluate(both)
        #expect(result.fired.map(\.rule) == [.w4, .w5, .w3])
        #expect(result.card?.rule == .w4)
    }

    @Test func quiet_showsOnlyW4AndW1() {
        let quiet = input("Proposal_Acme.pdf", edited: date(4), family: 20, version: 1, exportOf: 8,
                          members: proposalFamily(docxEdited: 0), sensitivity: .quiet)
        let result = WarningEngine.evaluate(quiet)
        #expect(result.fired.map(\.rule) == [.w5] && result.card == nil)
    }

    @Test func mutedDocument_noCard_reasonRecorded() {
        let result = WarningEngine.evaluate(input("resume_v3.pdf", familyMuted: true))
        #expect(result.card == nil)
        #expect(result.detail(for: result.fired[0]) == "Muted for this document")
        #expect(result.moreChecks == 0)
    }

    @Test func mutedDestination_noCard_reasonRecorded() {
        let result = WarningEngine.evaluate(input("resume_v3.pdf", destinationMuted: true))
        #expect(result.card == nil)
        #expect(result.detail(for: result.fired[0]) == "Muted for this destination")
    }

    // MARK: Why no card ("What happened" in Ledger › Warnings)

    @Test func reason_sensitivityNamesTheLevel() {
        let result = WarningEngine.evaluate(input("resume_v5.pdf", past: [past("resume_v5.pdf", file: 3)]))
        #expect(result.detail(for: result.fired[0]) == "Not shown on Balanced")
    }

    @Test func reason_coolDownSaysHowLongAgo_evenInStrict() {
        let recent = [ShownCard(rule: .w1, familyID: 10, at: now - 6 * 60 - 20)]
        let result = WarningEngine.evaluate(input("resume_v3.pdf", sensitivity: .strict, recent: recent))
        #expect(result.card == nil)
        #expect(result.detail(for: result.fired[0]) == "Already warned about this 6 minutes ago")
    }

    @Test func reason_coolDownUnderAMinute() {
        let recent = [ShownCard(rule: .w1, familyID: 10, at: now - 20)]
        let result = WarningEngine.evaluate(input("resume_v3.pdf", recent: recent))
        #expect(result.detail(for: result.fired[0]) == "Already warned about this less than a minute ago")
    }

    @Test func reason_softerCheckOutsideItsSevenDays() {
        let members = [FamilyFile(id: 2, name: "plan b.pdf", editedAt: date(20), relationToPicked: .unclear)]
        let result = WarningEngine.evaluate(input("plan a.pdf", edited: date(30), version: 1, members: members, sensitivity: .strict))
        #expect(result.detail(for: result.fired[0]) == "Not shown: the other version hasn't changed in the last 7 days")
    }

    @Test func reason_othersUnderMoreWhenACardShows() {
        let result = WarningEngine.evaluate(input("Proposal_Acme.pdf", edited: date(4), family: 20, version: 1, exportOf: 8,
                                                  members: proposalFamily(docxEdited: 0), known: ["Acme": 1]))
        let others = result.fired.filter { $0 != result.card }
        #expect(!others.isEmpty && others.allSatisfy { result.detail(for: $0) == "Under “more”" })
    }

    @Test func coolDown_sameRuleSameDocumentWithin10Minutes() {
        let recent = [ShownCard(rule: .w1, familyID: 10, at: now - 5 * 60)]
        let result = WarningEngine.evaluate(input("resume_v3.pdf", recent: recent))
        #expect(result.fired.map(\.rule) == [.w1])
        #expect(result.card == nil) // still recorded for the Ledger
    }

    @Test func coolDown_endsAfter10Minutes() {
        let recent = [ShownCard(rule: .w1, familyID: 10, at: now - 11 * 60)]
        #expect(WarningEngine.evaluate(input("resume_v3.pdf", recent: recent)).card?.rule == .w1)
    }

    @Test func coolDown_otherDocumentsStillWarn() {
        let recent = [ShownCard(rule: .w1, familyID: 99, at: now - 60)]
        #expect(WarningEngine.evaluate(input("resume_v3.pdf", recent: recent)).card?.rule == .w1)
    }
}


/// The whole path through the database: files grouped, a send recorded, its context gathered, W1 decided.
struct WarningStoreTests {
    @Test func olderResumeSentFromTheLedger() throws {
        let store = try Store.inMemory()
        let start = Date(timeIntervalSinceNow: -20 * 86_400)
        func add(_ name: String, daysLater: Double) throws -> Int64 {
            let date = start + daysLater * 86_400
            return try store.upsert(IndexedFile(path: "/t/\(name)", name: name, facts: FileFacts(sha256: name, sizeBytes: 2000, modifiedAt: date),
                                                createdAt: date, textSignature: TextSignature.make(Fixtures.resume)), inWatchedFolder: true)
        }
        _ = try add("resume_v3.pdf", daysLater: 0)
        _ = try add("resume_v5.pdf", daysLater: 13)
        try store.apply(FamilyEngine.build(files: store.evidence()))

        let destination = Destination(key: "lever:northwind", label: "Northwind", source: .rule)
        let sendID = try store.record(NewSend(path: "/t/resume_v3.pdf", fileName: "resume_v3.pdf", appBundleID: "com.google.Chrome",
                                              appName: "Chrome", url: "https://jobs.lever.co/northwind", pageTitle: "Apply",
                                              method: .axPanel),
                                      destination: destination, facts: FileFacts(sha256: "resume_v3.pdf"))
        let input = try #require(try store.warningInput(forSend: sendID))
        let result = WarningEngine.evaluate(input)
        #expect(result.card?.rule == .w1)
        #expect(result.card?.otherFile?.name == "resume_v5.pdf")

        let cardID = try store.record(result, forSend: sendID, familyID: input.familyID, fileID: input.fileID, sensitivity: .balanced)
        try store.setOutcome(warning: #require(cardID), "fixed", detail: "Picked resume_v5.pdf 20 s later")
        #expect(try store.warnings(outcome: "fixed").first?.rule == "W1")
    }

    /// The bug this replaced: a cool-down in Strict was stored as "Ledger only (Strict)".
    @Test func recordStoresTheRealReason() throws {
        let store = try Store.inMemory()
        let sendID = try store.record(NewSend(path: nil, fileName: "resume_v3.pdf", appBundleID: "com.google.Chrome", appName: "Chrome",
                                              url: nil, pageTitle: "Apply", method: .axPanel),
                                      destination: Destination(key: "lever:northwind", label: "Northwind", source: .rule), facts: nil)
        let w1 = Warning(rule: .w1), w2 = Warning(rule: .w2), w3 = Warning(rule: .w3), softer = Warning(rule: .softer)
        let result = WarningResult(fired: [w1, softer, w3, w2], card: nil,
                                   hidden: [.w1: .coolDown(minutesAgo: 6), .softer: .softerWindow, .w3: .sensitivity(.quiet),
                                            .w2: .mutedDestination])
        #expect(try store.record(result, forSend: sendID, familyID: nil, fileID: nil, sensitivity: .strict) == nil)
        let details = Dictionary(uniqueKeysWithValues: try store.warnings().map { ($0.rule, $0.detail ?? "") })
        #expect(details == ["W1": "Already warned about this 6 minutes ago",
                            "S": "Not shown: the other version hasn't changed in the last 7 days",
                            "W3": "Not shown on Quiet", "W2": "Muted for this destination"])
    }

    /// P-1: a Gmail draft to careers@palmonas.com is an identified destination, so W4 can fire from email.
    @Test func emailRecipientIsIdentified_andW4Fires() throws {
        let store = try Store.inMemory()
        _ = try store.record(NewSend(path: nil, fileName: "notes.pdf", appBundleID: "com.google.Chrome", appName: "Chrome",
                                     url: "https://boards.greenhouse.io/zamp", pageTitle: "Apply", method: .axPanel),
                             destination: Destination(key: "greenhouse:zamp", label: "Zamp", source: .rule), facts: nil)
        let sendID = try store.record(NewSend(path: "/t/Anshuraj_Baruah_Cover_Letter_Zamp.pdf", fileName: "Anshuraj_Baruah_Cover_Letter_Zamp.pdf", appBundleID: "com.google.Chrome",
                                              appName: "Chrome", url: "https://mail.google.com/mail/u/0/#inbox?compose=new",
                                              pageTitle: "Inbox - Gmail", method: .axPanel),
                                      destination: Destination(key: "email:palmonas.com", label: "Palmonas", source: .rule), facts: nil)
        let input = try #require(try store.warningInput(forSend: sendID))
        #expect(input.destinationIdentified)
        #expect(WarningEngine.evaluate(input).fired.first?.rule == .w4)
    }

    /// Apps and services aren't who a file is for: WhatsApp_Image.jpg sent to a careers page isn't "for WhatsApp".
    @Test func appAndServiceNamesAreNotCompanies() throws {
        let store = try Store.inMemory()
        _ = try store.record(NewSend(path: "/t/a.png", fileName: "a.png", appBundleID: "net.whatsapp.WhatsApp", appName: "WhatsApp",
                                     url: nil, pageTitle: "WhatsApp", method: .axPanel),
                             destination: Destination(key: "app:net.whatsapp.WhatsApp", label: "WhatsApp", source: .fallback), facts: nil)
        _ = try store.record(NewSend(path: "/t/b.pdf", fileName: "b.pdf", appBundleID: "com.google.Chrome", appName: "Chrome",
                                     url: "https://mail.google.com/", pageTitle: "Gmail", method: .axPanel),
                             destination: Destination(key: "gmail", label: "Gmail", source: .rule), facts: nil)
        let sendID = try store.record(NewSend(path: "/t/WhatsApp_Image_Gmail_Export.png", fileName: "WhatsApp_Image_Gmail_Export.png",
                                              appBundleID: "com.google.Chrome", appName: "Chrome", url: "https://careers.lyzr.ai/jobs/1",
                                              pageTitle: "Apply", method: .axPanel),
                                      destination: Destination(key: "domain:lyzr.ai", label: "lyzr.ai", source: .fallback), facts: nil)
        let input = try #require(try store.warningInput(forSend: sendID))
        #expect(input.knownOrganisations["WhatsApp"] == nil && input.knownOrganisations["Gmail"] == nil)
        #expect(!WarningEngine.evaluate(input).fired.contains { $0.rule == .w4 })
    }

    // MARK: PRD 8.5: companies and people are recipients, platforms are neither

    /// A small Resume family on disk: resume_v3.pdf, then resume_v5.pdf two weeks later.
    func resumeStore() throws -> Store {
        let store = try Store.inMemory()
        let start = Date(timeIntervalSinceNow: -20 * 86_400)
        for (name, days, text) in [("resume_v3.pdf", 0.0, Fixtures.resume), ("resume_v5.pdf", 13.0, Fixtures.resumeEdited)] {
            let date = start + days * 86_400
            _ = try store.upsert(IndexedFile(path: "/t/\(name)", name: name, facts: FileFacts(sha256: name, sizeBytes: 2000, modifiedAt: date),
                                             createdAt: date, textSignature: TextSignature.make(text)), inWatchedFolder: true)
        }
        try store.apply(FamilyEngine.build(files: store.evidence()))
        return store
    }

    func send(_ name: String, sha: String? = nil, to destination: Destination, url: String? = "https://mail.google.com/mail/u/0/",
              in store: Store) throws -> WarningResult {
        let id = try store.record(NewSend(path: "/t/\(name)", fileName: name, appBundleID: "com.google.Chrome", appName: "Chrome",
                                          url: url, pageTitle: "Inbox - Gmail", method: .axPanel),
                                  destination: destination, facts: FileFacts(sha256: sha ?? name))
        try store.apply(FamilyEngine.build(files: store.evidence()))
        return WarningEngine.evaluate(try #require(try store.warningInput(forSend: id)))
    }

    func person(_ address: String) -> Destination { Destination(key: "email-person:\(address)", label: address, source: .rule) }

    /// The bug: a resume to one person on 23 Nov made a different resume to a different person say
    /// "Gmail has an earlier version". Two people are two recipients.
    @Test func twoDifferentGmailPeople_sameFamily_silent() throws {
        let store = try resumeStore()
        _ = try send("resume_v3.pdf", to: person("meera@gmail.com"), in: store)
        let result = try send("resume_v5.pdf", to: person("rohit@gmail.com"), in: store)
        #expect(!result.fired.contains { [.w2, .w3, .w4].contains($0.rule) })
    }

    @Test func sameAddressTwice_editedFile_w3Fires() throws {
        let store = try resumeStore()
        _ = try send("resume_v5.pdf", to: person("meera@gmail.com"), in: store)
        let result = try send("resume_v5.pdf", sha: "edited", to: person("meera@gmail.com"), in: store)
        #expect(result.fired.contains { $0.rule == .w3 })
        #expect(!result.fired.contains { $0.rule == .w2 })
    }

    @Test func sameAddressTwice_sameFile_w2Fires() throws {
        let store = try resumeStore()
        _ = try send("resume_v5.pdf", to: person("meera@gmail.com"), in: store)
        #expect(try send("resume_v5.pdf", to: person("meera@gmail.com"), in: store).fired.contains { $0.rule == .w2 })
    }

    @Test func aPersonIsNotAnOrganisation_w4Quiet() throws {
        let store = try resumeStore()
        _ = try send("notes.pdf", to: Destination(key: "greenhouse:zamp", label: "Zamp", source: .rule), url: "https://boards.greenhouse.io/zamp", in: store)
        let id = try store.record(NewSend(path: "/t/Cover_Letter_Zamp.pdf", fileName: "Cover_Letter_Zamp.pdf", appBundleID: "com.google.Chrome",
                                          appName: "Chrome", url: "https://mail.google.com/", pageTitle: "Gmail", method: .axPanel),
                                  destination: person("meera@gmail.com"), facts: FileFacts(sha256: "z"))
        let input = try #require(try store.warningInput(forSend: id))
        #expect(input.destinationKind == .person && !input.destinationIdentified)
        #expect(!WarningEngine.evaluate(input).fired.contains { $0.rule == .w4 })
    }

    @Test func companyAddress_w4StillWorks() throws {
        let store = try resumeStore()
        _ = try send("notes.pdf", to: Destination(key: "greenhouse:zamp", label: "Zamp", source: .rule), url: "https://boards.greenhouse.io/zamp", in: store)
        let result = try send("Cover_Letter_Zamp.pdf", to: Destination(key: "email:palmonas.com", label: "Palmonas", source: .rule), in: store)
        #expect(result.card?.rule == .w4 && result.card?.token == "Zamp")
    }

    @Test func tailoredResumeIntoAGoogleForm_silent() throws {
        let store = try resumeStore()
        _ = try send("notes.pdf", to: Destination(key: "greenhouse:zinier", label: "Zinier", source: .rule), url: "https://boards.greenhouse.io/zinier", in: store)
        let form = Destination(key: "google-forms", label: "Google Forms", source: .rule)
        let id = try store.record(NewSend(path: "/t/Anshuraj_Baruah_Zinier_Resume.pdf", fileName: "Anshuraj_Baruah_Zinier_Resume.pdf",
                                          appBundleID: "com.google.Chrome", appName: "Chrome",
                                          url: "https://docs.google.com/forms/d/e/abc/viewform", pageTitle: "We are hiring PMs!", method: .axPanel),
                                  destination: form, facts: FileFacts(sha256: "zinier"))
        let input = try #require(try store.warningInput(forSend: id))
        #expect(input.destinationKind == .platform && !input.destinationIdentified)
        #expect(WarningEngine.evaluate(input).fired.isEmpty)
    }

    @Test func platformsAndPeopleNeverBecomeKnownCompanies() throws {
        let store = try resumeStore()
        _ = try send("a.pdf", to: Destination(key: "google-forms", label: "Google Forms", source: .rule), in: store)
        _ = try send("b.pdf", to: person("meera@gmail.com"), in: store)
        let id = try store.record(NewSend(path: "/t/c.pdf", fileName: "c.pdf", appBundleID: "com.google.Chrome", appName: "Chrome",
                                          url: "https://careers.lyzr.ai/1", pageTitle: "Apply", method: .axPanel),
                                  destination: Destination(key: "domain:lyzr.ai", label: "lyzr.ai", source: .fallback), facts: FileFacts(sha256: "c"))
        let known = try #require(try store.warningInput(forSend: id)).knownOrganisations
        #expect(known["Google Forms"] == nil && known["meera@gmail.com"] == nil && known["lyzr.ai"] != nil)
    }

    @Test func mailIsNotAnIdentifiedRecipient() throws {
        let store = try Store.inMemory()
        let sendID = try store.record(NewSend(path: nil, fileName: "Proposal_Acme.pdf", appBundleID: "com.apple.mail", appName: "Mail",
                                              url: nil, pageTitle: "New Message", method: .axPanel),
                                      destination: Destination(key: "app:com.apple.mail", label: "Mail", source: .fallback), facts: nil)
        #expect(try store.warningInput(forSend: sendID)?.destinationIdentified == false)
    }
}


/// FR-37 through the database: asked once per place, never again after a label or a dismissal.
struct UnknownDestinationStoreTests {
    func send(_ store: Store, title: String) throws -> Int64 {
        try store.record(NewSend(path: nil, fileName: "Budget_Q4.xlsx", appBundleID: "org.mozilla.firefox", appName: "Firefox",
                                 url: nil, pageTitle: title, method: .axPanel),
                         destination: Destination(key: "window:org.mozilla.firefox:\(title.lowercased())", label: "Unlabelled", source: .fallback),
                         facts: nil)
    }

    @Test func askedOnceThenNeverAgain() throws {
        let store = try Store.inMemory()
        let first = try send(store, title: "Upload")
        let input = try #require(try store.warningInput(forSend: first))
        #expect(input.askForLabel && !input.destinationIdentified)
        try store.markLabelAsked(destination: input.destinationID) // the card was shown (then dismissed)
        #expect(try store.warningInput(forSend: send(store, title: "Upload"))?.askForLabel == false)
        // A different unknown place is still asked about.
        #expect(try store.warningInput(forSend: send(store, title: "Attach files"))?.askForLabel == true)
    }

    @Test func labelledPlacesAreNeverAsked() throws {
        let store = try Store.inMemory()
        let first = try send(store, title: "Upload")
        try store.renameDestination(ofSend: first, to: "Acme finance", includingOthers: true) // FR-13 label rule
        #expect(try store.warningInput(forSend: send(store, title: "Upload"))?.askForLabel == false)
        #expect(try store.sends().first?.destinationLabel == "Acme finance")
    }
}
