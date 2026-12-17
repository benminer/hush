import Foundation

let players = ["Music", "Spotify", "Google Chrome"]

func chooseSource(current: String?, active: [String], paused: Bool) -> String? {
    if paused { return "Music" }
    if let current, active.contains(current) { return current }
    return players.first(where:active.contains)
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
    assert(chooseSource(current:nil,active:["Spotify","Google Chrome"],paused:false) == "Spotify")
    assert(chooseSource(current:"Spotify",active:players,paused:false) == "Spotify")
    assert(chooseSource(current:"Spotify",active:["Music"],paused:false) == "Music")
    assert(chooseSource(current:nil,active:[],paused:false) == nil)
    assert(chooseSource(current:nil,active:players,paused:false) == "Music")
    assert(chooseSource(current:"Google Chrome",active:players,paused:false) == "Google Chrome")
    assert(chooseSource(current:"Music",active:["Google Chrome"],paused:false) == "Google Chrome")
    assert(chooseSource(current:"Music",active:["Google Chrome"],paused:true) == "Music")
    let next = try Release(tag_name:"v1.10").newer(than:"1.6")
    let same = try Release(tag_name:"v1.6").newer(than:"1.6")
    assert(next && !same)
    assert((try? Release(tag_name:"vbad").newer(than:"1.6")) == nil)
}
