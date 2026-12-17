import Foundation
import Testing
@testable import CamCore

/// The public gallery on Google Drive. Ids and names are made up.
@Suite struct DriveTests {
    static let client = "123-abc.apps.googleusercontent.com"

    private func show(_ count: Int = 3) -> ShowRecord {
        var show = ShowRecord(id: "s", started: Date(timeIntervalSince1970: 1_700_000_000), mode: .comedian)
        show.photos = (0..<count).map {
            PhotoRecord(id: "comedian-01_20000\($0)-100_close", laugh: 1, taken: show.started.addingTimeInterval(Double($0)),
                        score: 0.5, laughing: 1, faces: [], who: 1, cut: .close)
        }
        return show
    }
    private func sent(_ show: ShowRecord) -> ShowRecord {
        var show = show
        show.drive = DriveCopy(folder: "F", link: "https://x", open: true, sent: Dictionary(uniqueKeysWithValues: show.photos.map {
            ($0.id, .init(file: "file-" + $0.id, mark: DriveCopy.mark($0, in: show)))
        }))
        return show
    }
    private func items(_ request: URLRequest) -> [String: String] {
        let parts = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: parts.map { ($0.name, $0.value ?? "") })
    }
    private func body(_ request: URLRequest) -> [String: Any] {
        ((try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]) ?? [:]
    }

    @Test func aNewShowIsAddedWholeAndThenUpToDate() {
        #expect(DrivePlan(show()).add.count == 3)
        #expect(DrivePlan(sent(show())).count == 0)
        #expect(DrivePlan(sent(show())).words == nil)
    }

    @Test func changesOnThePhoneAreCarriedOver() {
        var now = sent(show())
        now.photos[0].look = Look(preset: .mono)
        let gone = now.photos.removeLast().id
        let plan = DrivePlan(now)
        #expect(plan.change == [now.photos[0].id])
        #expect(plan.drop == [gone])
        #expect(plan.words == "1 to change, 1 to take out")
    }

    @Test func aNameThatComesLateRenamesTheFile() {
        var now = sent(show(1))
        now.photos[0].act = Act(slot: "a", name: "Bo Example", handle: "bo")
        #expect(DrivePlan(now).change.count == 1)
        #expect(DriveCopy.fileName(now.photos[0]).hasSuffix("_bo_200000-100_close.jpg"))
    }

    @Test func aHeartChangesNothing() {
        var now = sent(show())
        now.photos[0].liked = true
        #expect(DrivePlan(now).count == 0)
    }

    @Test func whatWasTakenOutInDriveStaysOut() {
        var now = sent(show())
        now.drive?.sent[now.photos[0].id]?.gone = true
        now.photos[0].look = Look(preset: .mono)
        #expect(DrivePlan(now).count == 0)
        #expect(now.drive?.count == 2)
        now.photos.removeFirst()
        #expect(DrivePlan(now).count == 0)
    }

    @Test func theTwoPhonesMakeTwoGalleries() {
        var a = show(), b = ShowRecord(id: "c", started: show().started)
        a.title = "Test Night"; b.title = "Test Night"
        #expect(DriveCopy.folderName(a) != DriveCopy.folderName(b))
    }

    @Test func anOldShowHasNoGallery() throws {
        let text = #"{"id":"a","started":0,"look":{"preset":"club","strength":0.7,"crop":true,"exposure":0},"photos":[],"laughs":0,"saved":{}}"#
        #expect(try JSONDecoder().decode(ShowRecord.self, from: Data(text.utf8)).drive == nil)
    }

    @Test func signInAsksForTheAppsOwnFilesOnly() {
        let url = DriveCall.signIn(client: Self.client, verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", state: "s1")
        let asked = items(URLRequest(url: url))
        #expect(asked["scope"] == "https://www.googleapis.com/auth/drive.file")
        #expect(asked["redirect_uri"] == "com.googleusercontent.apps.123-abc:/oauth2redirect")
        // The worked example of RFC 7636, appendix B.
        #expect(asked["code_challenge"] == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(DriveCall.secret().count == 43)
        #expect(DriveCall.secret() != DriveCall.secret())
    }

    @Test func onlyTheAnswerToThisSignInCounts() throws {
        let back = "com.googleusercontent.apps.123-abc:/oauth2redirect"
        #expect(try DriveCall.code(in: URL(string: back + "?state=s1&code=4%2Fxyz")!, state: "s1") == "4/xyz")
        #expect(throws: DriveFault.self) { try DriveCall.code(in: URL(string: back + "?state=other&code=x")!, state: "s1") }
        #expect(throws: DriveFault.cancelled) { try DriveCall.code(in: URL(string: back + "?state=s1&error=access_denied")!, state: "s1") }
    }

    @Test func secretsTravelInTheBodyNotTheAddress() {
        let request = DriveCall.refresh(client: Self.client, token: "1//a+b&c")
        #expect(request.url?.query == nil)
        #expect(String(decoding: request.httpBody!, as: UTF8.self).contains("refresh_token=1%2F%2Fa%2Bb%26c"))
    }

    @Test func theGalleryIsReadOnlyAndNotSearchable() {
        let sent = body(DriveCall.open("F"))
        #expect(sent["type"] as? String == "anyone")
        #expect(sent["role"] as? String == "reader")
        #expect(sent["allowFileDiscovery"] as? Bool == false)
    }

    @Test func anUploadSaysWhereItGoes() {
        let new = DriveCall.upload(name: "a.jpg", photo: "p", mark: "m", bytes: 10, into: "F")
        #expect(new.httpMethod == "POST")
        #expect(body(new)["parents"] as? [String] == ["F"])
        let again = DriveCall.upload(name: "a.jpg", photo: "p", mark: "m", bytes: 10, into: "F", replacing: "X")
        #expect(again.httpMethod == "PATCH")
        #expect(body(again)["parents"] == nil)
        #expect(again.url!.path.hasSuffix("/files/X"))
        #expect(items(DriveCall.inside("F", page: nil))["q"] == "'F' in parents and trashed = false")
    }

    @Test func aBrokenUploadCarriesOnWhereItStopped() {
        #expect(DriveCall.arrived("bytes=0-42") == 43)
        #expect(DriveCall.arrived(nil) == 0)
        let rest = DriveCall.send(to: URL(string: "https://x/y")!, from: 43, of: 100)
        #expect(rest.value(forHTTPHeaderField: "Content-Range") == "bytes 43-99/100")
    }

    @Test func faultsAreTold() {
        func drive(_ reason: String) -> Data { Data(#"{"error":{"message":"m","errors":[{"reason":"\#(reason)"}]}}"#.utf8) }
        #expect(DriveCall.fault(403, drive("userRateLimitExceeded")).passing)
        #expect(DriveCall.fault(503, Data()).passing)
        #expect(DriveCall.fault(403, drive("storageQuotaExceeded")) == .full)
        #expect(DriveCall.fault(404, drive("notFound")) == .missing)
        #expect(DriveCall.fault(400, Data(#"{"error":"invalid_grant"}"#.utf8)) == .signedOut)
        #expect(DriveCall.fault(403, drive("insufficientPermissions")) == .other("m"))
    }
}
