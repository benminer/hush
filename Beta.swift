import Foundation

func chooseSource(current: String?, music: Bool, chrome: Bool, paused: Bool) -> String? {
    if paused { return "Music" }
    if chrome && (current == "Google Chrome" || !music) { return "Google Chrome" }
    return music ? "Music" : nil
}

struct Release: Decodable {
    let tag_name: String
    func newer(than installed: String) throws -> Bool {
        let tag = String(tag_name.dropFirst())
        guard tag_name.first == "v", tag.range(of:"^[0-9]+[.][0-9]+([.][0-9]+)?$",options:.regularExpression) != nil else {
            throw URLError(.cannotParseResponse)
        }
        return tag.compare(installed,options:.numeric) == .orderedDescending
    }
}

func testBeta() throws {
    assert(chooseSource(current:nil,music:false,chrome:false,paused:false) == nil)
    assert(chooseSource(current:nil,music:true,chrome:true,paused:false) == "Music")
    assert(chooseSource(current:"Google Chrome",music:true,chrome:true,paused:false) == "Google Chrome")
    assert(chooseSource(current:"Music",music:false,chrome:true,paused:false) == "Google Chrome")
    assert(chooseSource(current:"Music",music:false,chrome:true,paused:true) == "Music")
    let next = try Release(tag_name:"v1.10").newer(than:"1.6")
    let same = try Release(tag_name:"v1.6").newer(than:"1.6")
    assert(next && !same)
    assert((try? Release(tag_name:"vbad").newer(than:"1.6")) == nil)
}
