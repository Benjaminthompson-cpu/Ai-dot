import Foundation
@main struct WeatherChecks {
    static func main()throws{
        func expect(_ ok:Bool,_ label:String){if !ok{fatalError(label)}}
        func query(_ text:String)->WeatherCore.Query{
            if case .lookup(let q)=WeatherCore.request(text){return q}
            fatalError("Expected weather query: "+text)
        }
        let london=query("What's the weather in London, UK today?")
        expect(london.town=="London" && london.qualifiers==["UK"] && london.horizon == .today,"town/qualifier/time")
        let rain=query("Will it rain in Truro tomorrow?")
        expect(rain.town=="Truro" && rain.horizon == .tomorrow,"natural rain")
        expect(query("7-day weather forecast for Truro, England").horizon == .week,"week")
        expect(query("weather tomorrow in Paris").horizon == .tomorrow,"time before locality")
        expect(query("Truro weather forecast").town=="Truro","place first")
        expect(query("Weather London UK").qualifiers==["UK"],"country suffix")
        expect(query("weather in St. Andrews, Scotland").town=="St. Andrews","punctuated town")
        expect(WeatherCore.request("Build a weather app") == .unrelated,"not a weather report")
        expect(WeatherCore.request("Explain temperature in physics") == .unrelated,"unrelated")
        expect(WeatherCore.request("weather in 10 Downing Street") == .clarify(WeatherCore.localityQuestion),"addresses rejected")
        expect(WeatherCore.request("weather near me") == .clarify(WeatherCore.localityQuestion),"no GPS")
        expect(WeatherCore.request("weather in London and my password is XYZ") == .clarify(WeatherCore.localityQuestion),"no chat leakage")
        expect(WeatherCore.request("weather in London next Friday") == .clarify(WeatherCore.timeQuestion),"unsupported dates")
        expect(WeatherCore.request("weather warnings in London") == .clarify(WeatherCore.warningQuestion),"no official alert claims")
        let places=try JSONDecoder().decode(WeatherCore.Locations.self,from:Data("""
        {"results":[{"id":1,"name":"London","latitude":51.5,"longitude":-0.12,"country":"United Kingdom","country_code":"GB","admin1":"England","admin2":"Greater London"},
        {"id":2,"name":"London","latitude":42.98,"longitude":-81.23,"country":"Canada","country_code":"CA","admin1":"Ontario"},
        {"id":3,"name":"London Mills","latitude":40.7,"longitude":-90.2,"country":"United States","country_code":"US"}]}
        """.utf8))
        let chosen:WeatherCore.Place
        switch WeatherCore.choose(london,places){case .one(let p):chosen=p;expect(p.id==1,"explicit UK")
        default:fatalError("Expected chosen place")}
        if case .ambiguous(let labels)=WeatherCore.choose(query("weather London"),places){expect(labels.count==2,"only exact matches")
        }else{fatalError("Must ask clarification for London")}
        if case .none=WeatherCore.choose(query("weather in London, Japan"),places){}else{fatalError("Wrong qualifier must not guess")}
        let forecast=try JSONDecoder().decode(WeatherCore.Forecast.self,from:Data("""
        {"timezone":"Europe/London","current_units":{"temperature_2m":"°C","apparent_temperature":"°C","wind_speed_10m":"mp/h"},
        "daily_units":{"temperature_2m_max":"°C","temperature_2m_min":"°C","precipitation_probability_max":"%"},
        "current":{"time":"2027-01-02T14:00","temperature_2m":6.8,"apparent_temperature":2.1,"weather_code":3,"wind_speed_10m":12.5},
        "daily":{"time":["2027-01-02","2027-01-03"],"weather_code":[55,63],"temperature_2m_max":[7.4,6.5],"temperature_2m_min":[1.5,1.3],"precipitation_probability_max":[78,96]}}
        """.utf8))
        let now=ISO8601DateFormatter().date(from:"2027-01-02T14:10:00Z")!
        let result=WeatherCore.format(london,place:chosen,forecast:forecast,now:now)
        expect(result?.contains("6.8°C")==true && result?.contains("78%")==true && result?.contains("Europe/London")==true,"current/today direct answer")
        let future=query("weather in London UK tomorrow")
        let result2=WeatherCore.format(future,place:chosen,forecast:forecast,now:now)
        expect(result2?.contains("96%")==true && result2?.contains("6.8°C")==false,"tomorrow only")
        expect(WeatherCore.format(london,place:chosen,forecast:forecast,now:now.addingTimeInterval(86400))==nil,"stale day rejected")
        expect(WeatherCore.format(london,place:chosen,forecast:forecast,now:now.addingTimeInterval(3*3600))?.contains("not fresh enough")==true,"stale current disclosed")
        expect(WeatherCore.weather(99)=="Thunderstorms with hail","WMO code")
        expect(WeatherCore.weather(123)=="Unrecognised weather code","unknown WMO")
        print("Weather checks passed: parser privacy, locality ambiguity, dated forecast and model limits")
    }
}
