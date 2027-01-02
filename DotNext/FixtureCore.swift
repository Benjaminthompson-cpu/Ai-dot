import Foundation

/// Read-only Premier League fixture data, using actual published team IDs and timestamps.
struct PLTeam: Codable, Equatable {let id:Int;let name:String;let short_name:String}
struct PLBootstrap: Codable {let teams:[PLTeam]}
struct PLFixture: Codable {
    let team_h:Int
    let team_a:Int
    let kickoff_time:String?
    let finished:Bool
}
enum FixtureCore {
    static func requested(_ question:String)->Bool {
        let q=question.lowercased()
        return q.contains("fixture") || q.contains("next match") || q.contains("next game") || q.contains("next play") || q.contains("when do lfc play") || q.contains("when do liverpool play")
    }
    static func team(_ question:String,_ teams:[PLTeam])->PLTeam? {
        let words=question.lowercased().split{!$0.isLetter && !$0.isNumber}.map(String.init)
        let phrase=" "+words.joined(separator:" ")+" "
        let aliases:[String:String]=["lfc":"Liverpool","reds":"Liverpool","man united":"Man Utd","manchester united":"Man Utd","mufc":"Man Utd","manchester city":"Man City","mcfc":"Man City","spurs":"Spurs","tottenham":"Spurs","wolves":"Wolves","newcastle":"Newcastle","villa":"Aston Villa","coventry":"Coventry City"]
        var candidates:[PLTeam]=[]
        for t in teams {
            let name=t.name.lowercased()
            let short=t.short_name.lowercased()
            let matched=phrase.contains(" "+name+" ") || (short.count>=3 && words.contains(short)) || aliases.contains{alias,value in value.caseInsensitiveCompare(t.name) == .orderedSame && phrase.contains(" "+alias+" ")}
            if matched{candidates.append(t)}
        }
        return candidates.count==1 ? candidates[0]:nil
    }
    static func matches(_ team:PLTeam?,all:Bool,teams:[PLTeam],fixtures:[PLFixture],now:Date)->[String] {
        if team==nil && !all{return []}
        var names:[Int:String]=[:];for t in teams{names[t.id]=t.name}
        let parser=ISO8601DateFormatter()
        let formatter=DateFormatter();formatter.locale=Locale(identifier:"en_GB");formatter.timeZone=TimeZone(identifier:"Europe/London");formatter.dateFormat="EEE d MMM yyyy · HH:mm z"
        var upcoming:[(date:Date,line:String)]=[]
        for f in fixtures {
            guard !f.finished,all || f.team_h==team?.id || f.team_a==team?.id,let raw=f.kickoff_time,let date=parser.date(from:raw),date>=now,let home=names[f.team_h],let away=names[f.team_a] else{continue}
            upcoming.append((date,"\n• "+formatter.string(from:date)+" — "+home+" v "+away))
        }
        return upcoming.sorted{$0.date<$1.date}.prefix(5).map{$0.line}
    }
}
