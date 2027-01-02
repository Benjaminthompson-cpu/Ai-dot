import Foundation

/// Read-only Premier League fixture/results data. Finished is the FPL source's explicit flag.
struct PLTeam: Codable, Equatable { let id:Int; let name:String; let short_name:String }
struct PLBootstrap: Codable { let teams:[PLTeam] }
struct PLFixture: Codable {
    let team_h:Int
    let team_a:Int
    let kickoff_time:String?
    let finished:Bool
    let team_h_score:Int?
    let team_a_score:Int?
    let started:Bool?
    let finished_provisional:Bool?
    let minutes:Int?
    // Preserve the old fixture-only initializer for existing callers/tests.
    init(team_h:Int,team_a:Int,kickoff_time:String?,finished:Bool,team_h_score:Int?=nil,team_a_score:Int?=nil,
         started:Bool?=nil,finished_provisional:Bool?=nil,minutes:Int?=nil) {
        self.team_h=team_h;self.team_a=team_a;self.kickoff_time=kickoff_time;self.finished=finished
        self.team_h_score=team_h_score;self.team_a_score=team_a_score;self.started=started
        self.finished_provisional=finished_provisional;self.minutes=minutes
    }
}
enum FixtureCore {
    enum Mode: Equatable { case upcoming, latestResult, recentResults, live }
    private enum Selection {
        case clubs([PLTeam]), all, ambiguous([PLTeam]), none
    }
    private enum DayScope: Equatable { case today, yesterday }
    // Aliases map to possible official feed names. The actual season's bootstrap always decides identity.
    private static let aliases:[String:[String]] = [
        "lfc":["Liverpool"], "reds":["Liverpool"], "liverpools":["Liverpool"],
        "mufc":["Man Utd","Manchester United"], "man united":["Man Utd","Manchester United"],
        "manchester united":["Man Utd","Manchester United"], "man utd":["Man Utd","Manchester United"],
        "mcfc":["Man City","Manchester City"], "manchester city":["Man City","Manchester City"],
        "man city":["Man City","Manchester City"], "spurs":["Spurs","Tottenham Hotspur","Tottenham"],
        "tottenham":["Spurs","Tottenham Hotspur","Tottenham"], "tottenham hotspur":["Spurs","Tottenham Hotspur","Tottenham"],
        "wolves":["Wolves","Wolverhampton Wanderers"], "wolverhampton":["Wolves","Wolverhampton Wanderers"],
        "newcastle":["Newcastle","Newcastle United"], "nufc":["Newcastle","Newcastle United"],
        "villa":["Aston Villa"], "avfc":["Aston Villa"], "coventry":["Coventry City","Coventry"],
        "nottingham forest":["Nott'm Forest","Nottingham Forest"], "nottm forest":["Nott'm Forest","Nottingham Forest"],
        "notts forest":["Nott'm Forest","Nottingham Forest"], "forest":["Nott'm Forest","Nottingham Forest"],
        "west ham":["West Ham","West Ham United"], "whufc":["West Ham","West Ham United"],
        "leeds":["Leeds","Leeds United"], "lufc":["Leeds","Leeds United"],
        "brighton":["Brighton","Brighton & Hove Albion"], "brighton hove albion":["Brighton","Brighton & Hove Albion"],
        "palace":["Crystal Palace"], "cpfc":["Crystal Palace"], "afc bournemouth":["Bournemouth","AFC Bournemouth"],
        "sunderland":["Sunderland"], "safc":["Sunderland"], "bournemouth":["Bournemouth","AFC Bournemouth"],
        "arsenal fc":["Arsenal"], "chelsea fc":["Chelsea"],"cfc":["Chelsea"],
        "everton fc":["Everton"],"efc":["Everton"], "fulham fc":["Fulham"],"ffc":["Fulham"],
        "brentford fc":["Brentford"], "burnley fc":["Burnley"], "ipswich":["Ipswich","Ipswich Town"], "hull":["Hull City","Hull"],
        "leicester":["Leicester","Leicester City"], "sheffield united":["Sheffield Utd","Sheffield United"],
        "southampton":["Southampton"], "luton":["Luton","Luton Town"]
    ]
    private static let routingClubWords = [
        "liverpool","arsenal","chelsea","everton","fulham","brentford","burnley","bournemouth",
        "crystal palace","aston villa","leeds","sunderland","brighton","manchester united",
        "manchester city","tottenham","west ham","newcastle","nottingham forest","coventry",
        "ipswich","hull city","leicester","sheffield united","southampton","luton","wolves",
        "liv","ars","che","ful","bre","bur","bou","cry","avl","bha","mun","mci",
        "tot","whu","nfo","cov","ips","lei","shu","sou","lut","wol","hul"
    ]
    private static let otherCompetitions = [
        "fa cup","facup","league cup","efl cup","carabao cup","carabao","efl championship","efl","championship",
        "champions league","europa league","conference league","uefa","world cup","fifa","international","nations league",
        "community shield","club world cup","super cup","friendly","friendlies","women","wsl","under 21","u21","under 18","u18",
        "all competitions","every competition","across competitions"
    ]
    private static func tokens(_ text:String)->[String] {
        text.lowercased().split{!$0.isLetter && !$0.isNumber}.map(String.init)
    }
    private static func phrase(_ text:String)->String { " "+tokens(text).joined(separator:" ")+" " }
    private static func has(_ normal:String,_ text:String)->Bool { normal.contains(phrase(text)) }
    private static func hasAny(_ normal:String,_ terms:[String])->Bool { terms.contains{has(normal,$0)} }
    private static func hasFootballContext(_ q:String)->Bool {
        hasAny(q,["football","soccer","premier league","premiership","epl","fc","f c"]) ||
        hasAny(q,routingClubWords) || aliases.keys.contains{has(q,$0)}
    }
    private static func explicitCount(_ question:String)->Int? {
        let words=tokens(question), counts=["one":1,"two":2,"three":3,"four":4,"five":5,"six":6,"seven":7,"eight":8,"nine":9,"ten":10]
        for i in words.indices where i>0 {
            if ["last","past","recent","next","latest"].contains(words[i-1]),let number=Int(words[i]) ?? counts[words[i]],number>0 {
                return min(number,10)
            }
        }
        return nil
    }
    static func mode(_ question:String)->Mode? {
        let q=phrase(question)
        guard !hasAny(q,otherCompetitions) else{return nil}
        // Reject explicit table/transfer/stats questions; this source answers matches only.
        guard !hasAny(q,["league table","standings","transfer news","transfer result","financial result","earnings result","exam result","quiz result","test result"]) else{return nil}
        let result=hasAny(q,["result","results","score","scores","scored","goals","who won","who win","did they win","did liverpool win","did lfc win",
                              "last match","last game","last play","last played","latest match","latest game","last played match","recent match","recent matches","recent games","previous match","previous game","full time","final score",
                              "how did","did win"]) ||
            (hasAny(q,["last","past","recent","previous"]) && hasAny(q,["matches","games","scores","results"]) && explicitCount(question) != nil)
        let live=hasAny(q,["live score","live scores","live result","live results","score now","score right now","score currently","currently playing","playing now","match live","game live","in progress"]) ||
            (has(q,"live") && result) ||
            (hasAny(q,["score","scores"]) && hasAny(q,["today","tonight","this evening","this morning"]))
        if live && hasFootballContext(q){return .live}
        if result && hasFootballContext(q){
            let recent=hasAny(q,["recent results","recent matches","recent games","last results","previous results","latest results","results","scores"]) ||
                (hasAny(q,["last","past","recent","previous"]) && explicitCount(question) != nil)
            return recent ? .recentResults : .latestResult
        }
        if hasAny(q,["fixture","fixtures","next match","next game","next play","upcoming match","upcoming matches","upcoming game","upcoming games","kickoff","kick off","match schedule"]) ||
            (hasFootballContext(q) && hasAny(q,["when do","when does","when will","when is","when are"]) && hasAny(q,["play","playing","match","game"])) ||
            (hasFootballContext(q) && has(q,"next") && hasAny(q,["matches","games"]) && explicitCount(question) != nil) {
            return .upcoming
        }
        // "Did Arsenal win?" needs no additional keyword, but must have club context.
        if hasFootballContext(q) && hasAny(q,["did","won","win","beat"]) && hasAny(q,["win","won","beat","draw","lose","lost"]) {
            return .latestResult
        }
        return nil
    }
    static func requested(_ question:String)->Bool { mode(question) != nil }

    static func matchingTeams(_ question:String,_ teams:[PLTeam])->[PLTeam] {
        let q=phrase(question), words=tokens(question)
        let originalWords=question.split{!$0.isLetter && !$0.isNumber}.map(String.init)
        return teams.filter{ t in
            let short=t.short_name.lowercased()
            let names=aliases.filter{ entry in
                entry.value.contains{phrase($0)==phrase(t.name)}
            }.keys
            return (!tokens(t.name).isEmpty && has(q,t.name)) ||
                   (short.count>=3 && (originalWords.contains(t.short_name.uppercased()) ||
                    (!["new","sun","eve","lee"].contains(short) && words.contains(short)))) ||
                   names.contains{has(q,$0)}
        }
    }
    static func team(_ question:String,_ teams:[PLTeam])->PLTeam? {
        let found=matchingTeams(question,teams)
        return found.count==1 ? found[0] : nil
    }
    private static func selection(_ question:String,_ teams:[PLTeam])->Selection {
        let found=matchingTeams(question,teams), q=phrase(question)
        if found.count==1 {
            // A named head-to-head opponent not in this season's feed is not a generic club result.
            if hasAny(q,["v","vs","versus"]){return .none}
            return .clubs(found)
        }
        if found.count==2 && hasAny(q,["v","vs","versus","against","beat","defeated","lost to"]){return .clubs(found)}
        if found.count>1{return .ambiguous(found)}
        if hasAny(q,["premier league","epl","premiership"]){return .all}
        return .none
    }
    private static func kickoff(_ raw:String?)->Date? {
        guard let raw else{return nil}
        let parser=ISO8601DateFormatter()
        if let date=parser.date(from:raw){return date}
        parser.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        return parser.date(from:raw)
    }
    private static func display(_ date:Date)->String {
        let formatter=DateFormatter();formatter.locale=Locale(identifier:"en_GB");formatter.timeZone=TimeZone(identifier:"Europe/London")
        formatter.dateFormat="EEE d MMM yyyy · HH:mm z"
        return formatter.string(from:date)
    }
    private static func withinScope(_ date:Date,now:Date,scope:DayScope?)->Bool {
        guard let scope else{return true}
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"Europe/London") ?? .current
        let day=scope == .today ? now : (calendar.date(byAdding:.day,value:-1,to:now) ?? now)
        return calendar.isDate(date,inSameDayAs:day)
    }
    private static func dayScope(_ question:String)->DayScope? {
        let q=phrase(question)
        if hasAny(q,["yesterday","last night"]){return .yesterday}
        if hasAny(q,["today","tonight","this evening","this morning"]){return .today}
        return nil
    }
    private static func limit(_ question:String,mode:Mode)->Int {
        if mode == .latestResult{return 1}
        if mode == .live{return 5}
        if let count=explicitCount(question){return count}
        if mode == .upcoming && hasAny(phrase(question),["next match","next game","next play","when do","when does","when is","when will"]) {return 1}
        return 5
    }
    private static func includes(_ f:PLFixture,clubs:[PLTeam],all:Bool)->Bool {
        if all{return true}
        if clubs.count==1{return f.team_h==clubs[0].id || f.team_a==clubs[0].id}
        if clubs.count==2{return (f.team_h==clubs[0].id && f.team_a==clubs[1].id) || (f.team_h==clubs[1].id && f.team_a==clubs[0].id)}
        return false
    }
    private static func lines(mode:Mode,clubs:[PLTeam],all:Bool,teams:[PLTeam],fixtures:[PLFixture],now:Date,scope:DayScope?,limit:Int)->[String] {
        if clubs.isEmpty && !all{return []}
        var names:[Int:String]=[:];for t in teams{names[t.id]=t.name}
        var matches:[(date:Date,line:String)]=[]
        for f in fixtures {
            guard includes(f,clubs:clubs,all:all),let date=kickoff(f.kickoff_time),withinScope(date,now:now,scope:scope),
                  let home=names[f.team_h],let away=names[f.team_a] else{continue}
            if mode == .upcoming {
                guard !f.finished,f.started != true,f.finished_provisional != true,date>=now else{continue}
                matches.append((date,"\n• "+display(date)+" — "+home+" v "+away))
                continue
            }
            // Scores are never replaced with zero. Null/negative values and future kickoffs are not results.
            guard date<=now,let h=f.team_h_score,let a=f.team_a_score,h>=0,a>=0 else{continue}
            let score=home+" "+String(h)+"–"+String(a)+" "+away
            if mode == .live {
                guard !f.finished else{continue}
                if f.finished_provisional == true {
                    matches.append((date,"\n• "+score+" — PROVISIONAL; final result not confirmed ("+display(date)+")"))
                } else if f.started == true {
                    let minute=f.minutes.flatMap{$0>0 && $0<=120 ? String($0)+" min · ":nil} ?? ""
                    matches.append((date,"\n• "+score+" — LIVE / in progress ("+minute+"kickoff "+display(date)+")"))
                }
                continue
            }
            guard f.finished else{continue}
            matches.append((date,"\n• "+display(date)+" — "+score+" (FT)"))
        }
        return matches.sorted{ lhs,rhs in
            if lhs.date==rhs.date{return lhs.line<rhs.line}
            return mode == .upcoming ? lhs.date<rhs.date : lhs.date>rhs.date
        }.prefix(limit).map{$0.line}
    }
    /// Compatible entry point used by older tests/callers. Five upcoming fixtures only.
    static func matches(_ team:PLTeam?,all:Bool,teams:[PLTeam],fixtures:[PLFixture],now:Date)->[String] {
        lines(mode:.upcoming,clubs:team.map{[$0]} ?? [],all:all,teams:teams,fixtures:fixtures,now:now,scope:nil,limit:5)
    }
    /// Direct answer grounded only in the official PL feed. Nil lets other permitted research handle unknown teams.
    static func answer(_ question:String,teams:[PLTeam],fixtures:[PLFixture],now:Date)->String? {
        guard let mode=mode(question) else{return nil}
        let clubs:[PLTeam],all:Bool
        switch selection(question,teams) {
        case .clubs(let list):clubs=list;all=false
        case .all:clubs=[];all=true
        case .ambiguous(let list):
            return "Which Premier League club or head-to-head match do you mean? I found "+list.map{$0.name}.joined(separator:", ")+". Use one club, or name both with ‘vs’."
        case .none:return nil
        }
        let subject=all ? "Premier League" : clubs.map{$0.name}.joined(separator:" vs ")
        let scope=dayScope(question)
        let suffix="\n\nPremier League matches only; does not include cups or other competitions. UK times. Checked "+display(now)+"."
        let subjectLine:String
        switch mode {
        case .upcoming: subjectLine="Upcoming Premier League fixtures"+(all ? "" : " — "+subject)
        case .latestResult:subjectLine="Latest completed Premier League result"+(all ? "" : " — "+subject)
        case .recentResults:subjectLine="Recent completed Premier League results"+(all ? "" : " — "+subject)
        case .live:subjectLine="Live Premier League scores"+(all ? "" : " — "+subject)
        }
        let requestedLimit=limit(question,mode:mode)
        let result=lines(mode:mode,clubs:clubs,all:all,teams:teams,fixtures:fixtures,now:now,scope:scope,limit:requestedLimit)
        let dateLabel=scope == .today ? " today" : scope == .yesterday ? " yesterday" : ""
        if !result.isEmpty { return subjectLine+dateLabel+":"+result.joined()+suffix }
        if mode == .live {
            // Never call an old final result live. A completed fixture today is a separately labelled fallback.
            let recent=lines(mode:.latestResult,clubs:clubs,all:all,teams:teams,fixtures:fixtures,now:now,scope:scope,limit:1)
            var answer=subjectLine+": no live or provisional score is reported"+dateLabel+"."
            if !recent.isEmpty {
                answer += "\nLatest completed Premier League result"+dateLabel+":"
                answer += recent.joined()
            }
            answer += suffix
            return answer
        }
        let none=mode == .upcoming ? "no confirmed future kickoff returned" : "no completed match with a verified final score returned"
        return subjectLine+": "+none+dateLabel+"."+suffix
    }
}
