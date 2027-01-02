import Foundation

/// Standalone tests: swiftc FixtureCore.swift FixtureResultChecks.swift -o /tmp/ThompsonFixtureChecks
@main struct FixtureResultChecks {
    static func main() throws {
        func expect(_ value:Bool,_ message:String) { if !value { fatalError(message) } }
        let teams=[
            PLTeam(id:14,name:"Liverpool",short_name:"LIV"),
            PLTeam(id:2,name:"Aston Villa",short_name:"AVL"),
            PLTeam(id:3,name:"Coventry City",short_name:"COV"),
            PLTeam(id:4,name:"Man Utd",short_name:"MUN"),
            PLTeam(id:5,name:"Spurs",short_name:"TOT"),
            PLTeam(id:6,name:"Newcastle",short_name:"NEW"),
            PLTeam(id:7,name:"AFC Bournemouth",short_name:"BOU"),
            PLTeam(id:8,name:"Arsenal",short_name:"ARS"),
            PLTeam(id:9,name:"Hull City",short_name:"HUL"),
            PLTeam(id:10,name:"Nott'm Forest",short_name:"NFO")
        ]
        expect(FixtureCore.requested("Liverpool FC latest result"),"Natural Liverpool result route")
        expect(FixtureCore.mode("What's the LFC result?") == .latestResult,"LFC result route")
        expect(FixtureCore.mode("Liverpool last 3 games") == .recentResults,"Requested recent game count route")
        expect(FixtureCore.mode("Man United fixtures") == .upcoming,"Upcoming fixture route")
        expect(FixtureCore.mode("LFC live score") == .live,"Live score route")
        expect(FixtureCore.mode("Liverpool score today") == .live,"Today's score uses live mode and labelled final fallback")
        expect(FixtureCore.mode("Hull City last result") == .latestResult,"Current-season Hull route")
        expect(!FixtureCore.requested("latest Liverpool Champions League result"),"Explicit other competition")
        expect(!FixtureCore.requested("Liverpool FA Cup score"),"FA Cup not PL")
        expect(!FixtureCore.requested("Liverpool latest result in all competitions"),"All-comps result not silently PL")
        expect(!FixtureCore.requested("latest exam result"),"Unrelated result not sports")
        expect(!FixtureCore.requested("new test results"),"No accidental NEW short-code route")
        expect(FixtureCore.team("AFC Bournemouth results",teams)?.id==7,"AFC must not shadow Bournemouth")
        expect(FixtureCore.team("new Liverpool score",teams)?.id==14,"Do not mistake lowercase new for Newcastle")
        expect(FixtureCore.team("Nott'm Forest result",teams)?.id==10,"Apostrophe normalized")
        expect(FixtureCore.team("Nottingham Forest result",teams)?.id==10,"Expanded club name")
        expect(FixtureCore.team("Spurs results",teams)?.id==5,"Spurs alias")
        expect(FixtureCore.team("Man United latest result",teams)?.id==4,"Full club alias")
        expect(FixtureCore.team("Liverpool Coventry fixtures",teams)==nil,"Do not guess ambiguous clubs")
        let data=Data("""
        [
          {"team_h":3,"team_a":14,"kickoff_time":"2026-12-01T15:00:00Z","finished":true,"started":true,"finished_provisional":true,"team_h_score":1,"team_a_score":1,"minutes":90},
          {"team_h":14,"team_a":4,"kickoff_time":"2026-12-21T15:00:00Z","finished":true,"started":true,"team_h_score":3,"team_a_score":0},
          {"team_h":2,"team_a":14,"kickoff_time":"2026-12-30T20:00:00Z","finished":true,"finished_provisional":true,"started":true,"team_h_score":2,"team_a_score":5,"minutes":90},
          {"team_h":14,"team_a":5,"kickoff_time":"2027-01-02T10:00:00Z","finished":false,"started":true,"finished_provisional":true,"team_h_score":2,"team_a_score":2,"minutes":90},
          {"team_h":14,"team_a":9,"kickoff_time":"2027-01-02T11:00:00Z","finished":false,"started":true,"finished_provisional":false,"team_h_score":1,"team_a_score":0,"minutes":42},
          {"team_h":14,"team_a":7,"kickoff_time":"2027-01-02T13:00:00Z","finished":false,"started":false,"team_h_score":null,"team_a_score":null},
          {"team_h":14,"team_a":8,"kickoff_time":"2027-01-04T13:00:00Z","finished":false,"started":false},
          {"team_h":14,"team_a":6,"kickoff_time":"2027-01-02T09:00:00Z","finished":true,"team_h_score":null,"team_a_score":0}
        ]
        """.utf8)
        let fixtures=try JSONDecoder().decode([PLFixture].self,from:data)
        expect(fixtures[2].finished && fixtures[2].finished_provisional==true && fixtures[2].team_a_score==5,"Decode official result fields")
        let now=ISO8601DateFormatter().date(from:"2027-01-02T12:00:00Z")!
        func answer(_ question:String,_ records:[PLFixture]?=nil)->String {
            FixtureCore.answer(question,teams:teams,fixtures:records ?? fixtures,now:now) ?? ""
        }
        let latest=answer("Liverpool FC latest result")
        expect(latest.contains("Aston Villa 2–5 Liverpool (FT)"),"Actual latest completed PL score, not provisional")
        expect(latest.contains("30 Dec 2026") && latest.contains("Premier League matches only"),"Date and competition scope")
        expect(!latest.contains("Spurs") && !latest.contains("Hull City"),"Exclude provisional/live from completed result")
        expect(!latest.contains("Newcastle"),"Missing scores excluded, never zero-filled")
        let recent=answer("Liverpool last 2 results")
        expect(recent.contains("Aston Villa 2–5 Liverpool") && recent.contains("Liverpool 3–0 Man Utd") && !recent.contains("Coventry"),"Correct recent limit and zero score retained")
        let live=answer("Liverpool live score")
        expect(live.contains("Liverpool 1–0 Hull City — LIVE") && live.contains("42 min"),"Source-reported live score")
        expect(live.contains("Liverpool 2–2 Spurs — PROVISIONAL") && live.contains("final result not confirmed"),"Provisional score labelled separately")
        expect(!live.contains("(FT)"),"No old result presented as live")
        let liveFallback=answer("LFC live score",fixtures.filter{$0.finished || $0.started != true})
        expect(liveFallback.contains("no live or provisional score") && liveFallback.contains("Aston Villa 2–5 Liverpool (FT)"),"Explicit no-live status with labelled last final")
        let today=answer("Liverpool result today")
        expect(today.contains("no completed match with a verified final score") && !today.contains("Aston Villa"),"Today's result not stale")
        let match=answer("Liverpool vs Aston Villa latest result")
        expect(match.contains("Aston Villa 2–5 Liverpool (FT)") && !match.contains("Man Utd"),"Two-club head-to-head")
        expect(answer("Liverpool Coventry fixtures").contains("Which Premier League club"),"Ambiguous query requests clarification")
        expect(answer("Liverpool vs Wrexham result").isEmpty,"Unknown head-to-head opponent not silently ignored")
        let future=answer("Liverpool next game")
        expect(future.contains("Liverpool v AFC Bournemouth") && !future.contains("Liverpool v Arsenal") && !future.contains("Spurs"),"Next confirmed upcoming only")
        expect(answer("Premier League latest results").contains("Recent completed Premier League results"),"League-wide result route")
        expect(answer("Liverpool FA Cup result").isEmpty,"Non-PL not answered with PL data")
        expect(answer("football scores").isEmpty,"Unknown scope available for broader supported research")
        print("Premier League result, live/provisional, routing, scope, alias and fixture checks passed.")
    }
}
