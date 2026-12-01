import Foundation
import Testing
@testable import FallbackCore

/// One test per row of the PRD 9.5 table, using the real Resources/destinations.json.
struct DestinationResolverTests {
    let resolver: DestinationResolver = {
        let json = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../Resources/destinations.json").standardized
        return try! DestinationResolver(json: Data(contentsOf: json))
    }()

    func web(_ url: String, title: String = "", app: String = "com.google.Chrome") -> Destination {
        resolver.resolve(url: url, title: title, appBundleID: app, appName: "Google Chrome")
    }

    @Test func workdayTenant() {
        #expect(web("https://razorpay.wd3.myworkdayjobs.com/en-US/careers/job/PM_123")
                == Destination(key: "workday:razorpay", label: "Razorpay", source: .rule))
    }

    @Test(arguments: ["https://boards.greenhouse.io/acme/jobs/42", "https://job-boards.greenhouse.io/acme/jobs/42"])
    func greenhouseCompany(url: String) {
        #expect(web(url) == Destination(key: "greenhouse:acme", label: "Acme", source: .rule))
    }

    @Test func leverCompany() {
        #expect(web("https://jobs.lever.co/emergent/1b2c3d").label == "Emergent")
    }

    @Test func ashbyCompany() {
        #expect(web("https://jobs.ashbyhq.com/notion/abc").label == "Notion")
    }

    @Test func linkedInCompanyFromTitle() {
        let found = web("https://www.linkedin.com/jobs/view/4012345", title: "Product Manager | Razorpay | LinkedIn")
        #expect(found == Destination(key: "linkedin:razorpay", label: "Razorpay", source: .rule))
    }

    @Test func naukriCompanyFromTitle() {
        let found = web("https://www.naukri.com/job-listings-pm-123", title: "Product Manager - Globex - 3 to 6 years of experience")
        #expect(found.label == "Globex")
    }

    @Test func naukriWithoutCompanyFallsBack() {
        #expect(web("https://www.naukri.com/mnjuser/homepage", title: "Home").label == "Naukri")
    }

    @Test func gmail() {
        #expect(web("https://mail.google.com/mail/u/0/#inbox?compose=new") == Destination(key: "gmail", label: "Gmail", source: .rule))
    }

    @Test(arguments: ["https://outlook.live.com/mail/0/", "https://outlook.office.com/mail/"])
    func outlook(url: String) {
        #expect(web(url).label == "Outlook")
    }

    @Test func whatsAppWeb() {
        #expect(web("https://web.whatsapp.com/").label == "WhatsApp Web")
    }

    @Test func anythingElseUsesMainDomain() {
        #expect(web("https://careers.acme.co.in/apply/pm") == Destination(key: "domain:acme.co.in", label: "acme.co.in", source: .fallback))
        #expect(web("https://www.ilovepdf.com/pdf_to_word").label == "ilovepdf.com")
    }

    // Native apps (PRD 9.5, "For native apps")

    @Test func slackChannelFromWindowTitle() {
        let found = resolver.resolve(url: nil, title: "new-channel (Channel) - testfallback - Slack",
                                     appBundleID: "com.tinyspeck.slackmacgap", appName: "Slack")
        #expect(found == Destination(key: "slack:testfallback/#new-channel", label: "#new-channel", source: .rule))
    }

    @Test func slackDirectMessage() {
        let found = resolver.resolve(url: nil, title: "Meera Iyer (DM) - acme - Slack",
                                     appBundleID: "com.tinyspeck.slackmacgap", appName: "Slack")
        #expect(found.label == "Meera Iyer")
    }

    @Test func nativeAppWithoutRuleUsesAppName() {
        let found = resolver.resolve(url: nil, title: "WhatsApp", appBundleID: "net.whatsapp.WhatsApp", appName: "WhatsApp")
        #expect(found == Destination(key: "app:net.whatsapp.WhatsApp", label: "WhatsApp", source: .fallback))
    }

    @Test func localPageIsNamedByItsTitle() {
        let found = resolver.resolve(url: "file:///Users/me/upload-test.html?company=Acme", title: "Acme · Careers",
                                     appBundleID: "com.google.Chrome", appName: "Google Chrome")
        #expect(found == Destination(key: "page:acme", label: "Acme", source: .fallback))
    }

    @Test func browserWithoutAddressIsUnknown_perWindow() {
        let upload = resolver.resolve(url: nil, title: "Upload - Google Chrome – Anshu", appBundleID: "com.google.Chrome", appName: "Google Chrome")
        #expect(upload == Destination(key: "window:com.google.Chrome:upload", label: "Unlabelled", source: .fallback))
        #expect(DestinationResolver.isUnknown(key: upload.key))
        let other = resolver.resolve(url: nil, title: "Attach files — Mozilla Firefox", appBundleID: "org.mozilla.firefox", appName: "Firefox")
        #expect(other.key == "window:org.mozilla.firefox:attach files")
    }

    @Test func nativeAppsAreNeverUnknown() {
        let mail = resolver.resolve(url: nil, title: "New Message", appBundleID: "com.apple.mail", appName: "Mail")
        #expect(!DestinationResolver.isUnknown(key: mail.key))
    }

    @Test func localPageWithoutTitleUsesAppName() {
        let found = resolver.resolve(url: "file:///Users/me/upload-test.html", title: "",
                                     appBundleID: "com.apple.mail", appName: "Mail")
        #expect(found.key == "app:com.apple.mail")
    }

    // MARK: P-1, the email recipient as the destination

    @Test func companyRecipientBecomesTheDestination() {
        let found = resolver.resolve(recipients: ["careers@palmonas.com"])
        #expect(found == Destination(key: "email:palmonas.com", label: "Palmonas", source: .rule))
    }

    @Test func recipientSubdomainsAndCountrySuffixesUseTheMainDomain() {
        #expect(resolver.resolve(recipients: ["hr@careers.acme.co.in"])?.key == "email:acme.co.in")
        #expect(resolver.resolve(recipients: ["a@acme.com", "B@Mail.Acme.com"])?.label == "Acme")
    }

    /// A personal address is a person: keyed on the full address, labelled with it, never an organisation.
    @Test(arguments: ["friend@gmail.com", "me@icloud.com", "x@yahoo.co.in", "p@proton.me"])
    func personalAddressIsThePerson(address: String) {
        let found = resolver.resolve(recipients: [address.uppercased()])
        #expect(found == Destination(key: "email-person:\(address)", label: address, source: .rule))
        #expect(DestinationResolver.kind(key: found!.key) == .person)
    }

    @Test func severalPeopleAreOneSortedDestination() {
        #expect(resolver.resolve(recipients: ["rohit@gmail.com", "meera@icloud.com"])?.key == "email-person:meera@icloud.com, rohit@gmail.com")
    }

    @Test func companyAddressIsTheCompany() {
        let found = resolver.resolve(recipients: ["careers@palmonas.com"])!
        #expect(found.key == "email:palmonas.com" && DestinationResolver.kind(key: found.key) == .company)
    }

    // MARK: Platforms are neither a company nor a person (PRD 8.5)

    @Test(arguments: [
        ("https://docs.google.com/forms/d/e/1FAIpQLSdn/viewform", "google-forms"),
        ("https://forms.gle/abc123", "google-forms"),
        ("https://drive.google.com/drive/my-drive", "google-drive"),
        ("https://www.dropbox.com/request/abc", "dropbox"),
        ("https://wetransfer.com/", "wetransfer"),
        ("https://acme.typeform.com/to/xyz", "typeform"),
        ("https://www.linkedin.com/sharing/compose", "linkedin"),
        ("https://www.linkedin.com/feed/", "linkedin"),
    ])
    func platforms(url: String, key: String) {
        let found = web(url, title: "Anything")
        #expect(found.key == key)
        #expect(DestinationResolver.kind(key: found.key) == .platform)
    }

    @Test func linkedInJobsStillResolveToTheCompany() {
        let found = web("https://www.linkedin.com/jobs/view/4012345", title: "Product Manager | Razorpay | LinkedIn")
        #expect(DestinationResolver.kind(key: found.key) == .company)
    }

    @Test func otherGoogleDocsAreNotForms() {
        #expect(web("https://docs.google.com/document/d/abc/edit").key == "domain:google.com")
    }

    @Test func kinds() {
        #expect(DestinationResolver.kind(key: "gmail") == .unknown)
        #expect(DestinationResolver.kind(key: "app:com.apple.mail") == .unknown)
        #expect(DestinationResolver.kind(key: "window:com.google.Chrome:upload") == .unknown)
        #expect(DestinationResolver.kind(key: "lever:northwind") == .company)
        #expect(DestinationResolver.kind(key: "slack:workspace/#hiring") == .company)
    }

    @Test func recipientsAtDifferentCompaniesNeverGuess() {
        #expect(resolver.resolve(recipients: ["a@acme.com", "b@globex.com"]) == nil)
        #expect(resolver.resolve(recipients: ["a@acme.com", "friend@gmail.com"]) == nil)
    }

    @Test func nothingReadableKeepsTodaysBehaviour() {
        #expect(resolver.resolve(recipients: []) == nil)
        #expect(resolver.resolve(recipients: ["Meera Iyer", "not-an-address@", "@acme.com"]) == nil)
    }
}
