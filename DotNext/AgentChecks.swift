import Foundation
@main struct Checks {
 static func main() {
    func expect(_ x:Bool,_ message:String){if !x{fatalError(message)}}
    expect(AgentCore.calculate("12×8")==96,"multiplication")
    expect(AgentCore.calculate("(2+3)^2")==25,"precedence")
    expect(AgentCore.calculate("5/0")==nil,"divide by zero")
    expect(AgentCore.calculate("import os")==nil,"no eval")
    expect(AgentCore.calculate("15%")==0.15,"percentage")
    expect(!AgentCore.validKey("Thompson Dot",for:.router),"reject key name")
    expect(!AgentCore.validKey("sk-or-••••••••••••••••",for:.router),"reject masked key")
    expect(AgentCore.validKey("sk-or-test-fixture-1234567890",for:.router),"full formatted key")
    expect(!AgentCore.validKey("sk-or-test fixture-1234567890",for:.router),"reject internal whitespace")
    let a=Fact(text:"Learn Swift programming",tag:"coding")
    let b=Fact(text:"Watch football",tag:"sports")
    expect(AgentCore.matches("Swift coding",[b,a]).first?.id==a.id,"relevant memory")
    let model=Brain.router.body([["role":"user","content":"hi"]])
    expect(model["model"] as? String=="openrouter/free","free router")
    let provider=model["provider"] as? [String:Any]
    expect((provider?["max_price"] as? [String:Int])?["prompt"]==0,"zero price")
    var db=Notebook();let date=Date(timeIntervalSince1970:0)
    for _ in 0..<Brain.router.dailyCap{expect(db.reserve(.router,now:date),"count")}
    expect(!db.reserve(.router,now:date),"quota")
    expect(db.reserve(.router,now:date.addingTimeInterval(86400)),"reset")
    let hidden=AgentCore.context("Swift",history:[],memory:[a],useMemory:false,sources:[],file:nil)
    expect(!hidden.last!.values.joined().contains(a.text),"memory consent")
    let shown=AgentCore.context("Swift",history:[],memory:[a],useMemory:true,sources:[],file:nil)
    expect(shown.last!.values.joined().contains(a.text),"relevant opt-in context")
    let sampleTeams=[PLTeam(id:14,name:"Liverpool",short_name:"LIV"),PLTeam(id:3,name:"Coventry City",short_name:"COV")]
    expect(FixtureCore.team("LFC fixtures",sampleTeams)?.id==14,"Liverpool alias")
    expect(FixtureCore.team("Liverpool Coventry fixtures",sampleTeams)==nil,"avoid ambiguous")
    let sampleFixtures=[PLFixture(team_h:14,team_a:3,kickoff_time:"2027-01-02T15:00:00Z",finished:false),PLFixture(team_h:3,team_a:14,kickoff_time:"2026-12-01T15:00:00Z",finished:true)]
    let base=ISO8601DateFormatter().date(from:"2027-01-02T12:00:00Z")!
    let results=FixtureCore.matches(sampleTeams[0],all:false,teams:sampleTeams,fixtures:sampleFixtures,now:base)
    expect(results.count==1 && results[0].contains("Liverpool v Coventry City"),"direct fixture answer")
    let source=Source(title:"Swift programming",url:"https://en.wikipedia.org/wiki/Swift_(programming_language)",excerpt:"Swift is a programming language.",checked:Date())
    expect(AgentCore.referenceAnswer("Swift programming",sources:[source]).contains("Swift is a programming language."),"direct reference text")
    expect(!AgentCore.localPrompt(question:"Swift",history:[],memory:[a],useMemory:false,sources:[],file:nil).contains(a.text),"local memory consent")
    print("Passed calculator, memory retrieval/consent, free routing, local quota reset, fixture formatting and reference fallback")
 }
}
