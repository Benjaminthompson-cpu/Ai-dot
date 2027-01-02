import Foundation

enum WeatherCore {
    enum Horizon: Equatable { case overview,current,today,tomorrow,week }
    struct Query: Equatable { let town:String;let qualifiers:[String];let horizon:Horizon }
    enum Request: Equatable { case unrelated,clarify(String),lookup(Query) }
    static let localityQuestion="Which town or city? Include its country or region if the name is shared by several places."
    static let timeQuestion="I can check current conditions, today, tomorrow or the next seven days. Which town and time would you like?"
    static let warningQuestion="This tool provides model-based forecasts, not live official warnings. Check your national meteorological service for weather alerts."
    private static let topic="\\b(weather|forecast|temperature|rain(?:ing)?|snow(?:ing)?|wind(?:y)?|hot|cold|sunny)\\b"
    private static let blockedPlaceWords:Set<String>=["my","your","our","here","there","near","around","me","home","work","office","and","or","from","for","at","in","now","today","tomorrow","next","week","weather","forecast","temperature","rain","snow","wind","password","token","secret","key","email","street","road","avenue","lane","address","postcode","please","would","could","thanks","tell","show","check","is","it","will","what","how"]
    private static let countrySuffixes:[String]=["United Kingdom","United States","New Zealand","South Africa","Great Britain","Northern Ireland","England","Scotland","Wales","Ireland","Canada","Australia","France","Germany","Spain","Italy","Japan","India","U.K.","U.S.A.","USA","UK","GB","US"]
    static func norm(_ value:String)->String {
        value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .lowercased().split(whereSeparator:{!$0.isLetter && !$0.isNumber}).joined(separator:" ")
    }
    private static func match(_ text:String,_ pattern:String)->[String]? {
        guard let re=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive]),
              let m=re.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) else{return nil}
        return (0..<m.numberOfRanges).map { i in Range(m.range(at:i),in:text).map{String(text[$0])} ?? "" }
    }
    private static func search(_ text:String,_ pattern:String)->Bool {match(text,pattern) != nil}
    private static func removingMatch(_ text:String,_ pattern:String)->(String,Bool){
        guard let re=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive]),
              let m=re.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
              let range=Range(m.range,in:text) else{return (text,false)}
        var result=text;result.removeSubrange(range);return (result.trimmingCharacters(in:.whitespaces),true)
    }
    private static func place(_ value:String)->(String,[String])? {
        var parts=value.split(separator:",",omittingEmptySubsequences:false).map { $0.trimmingCharacters(in:.whitespaces) }
        guard !parts.isEmpty,parts.count<=3 else{return nil}
        if parts.count==1 {
            for suffix in countrySuffixes {
                let end=" "+suffix
                if parts[0].lowercased().hasSuffix(end.lowercased()),parts[0].count>end.count {
                    parts=[String(parts[0].dropLast(end.count)).trimmingCharacters(in:.whitespaces),suffix];break
                }
            }
        }
        // Accept only short locality/region names, never street addresses, coordinates, sentences or secrets.
        guard parts.joined(separator:", ").count<=100,
              parts.allSatisfy({ p in
                !p.isEmpty && p.count<=65 &&
                search(p,"^[\\p{L}\\p{M}][\\p{L}\\p{M} .’'‐–-]*$") &&
                p.split(whereSeparator:{$0.isWhitespace}).count<=6 &&
                !norm(p).split(separator:" ").contains(where:{blockedPlaceWords.contains(String($0))})
              }) else{return nil}
        return (parts[0],Array(parts.dropFirst()))
    }
    static func request(_ question:String)->Request {
        let q=question.trimmingCharacters(in:.whitespacesAndNewlines)
        guard q.count<=220,!q.contains("\n"),!q.contains("\r"),search(q,topic) else{return .unrelated}
        // Weather words alone can be a topic, not a live forecast (e.g. weather app development).
        if search(q,"\\b(?:weather|forecast)\\s+(?:app|api|code|model|station|system|data|widget|service|website|meaning|reporting)\\b") {return .unrelated}
        if search(q,"\\b(?:weather|storm|flood|snow|wind|rain)\\s+(?:alerts?|warnings?)\\b") {return .clarify(warningQuestion)}
        var text=q.replacingOccurrences(of:"’",with:"'").trimmingCharacters(in:CharacterSet.whitespaces.union(CharacterSet(charactersIn:"?!.")))
        text=text.replacingOccurrences(of:"\\s+",with:" ",options:.regularExpression)
        var horizon:Horizon = .overview
        let suffixes:[(String,Horizon)]=[
            ("(?:\\s+)(?:(?:for )?(?:the )?next (?:7|seven) days|this week|(?:7|seven)[ -]day forecast)$",.week),
            ("\\s+(?:right now|now|currently)$",.current),("\\s+today$",.today),("\\s+tomorrow$",.tomorrow)
        ]
        for (pat,h) in suffixes {let result=removingMatch(text,pat);if result.1{text=result.0;horizon=h;break}}
        if search(text,"\\b(?:yesterday|tonight|weekend|next month|next year|next week|next (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\\b"){return .clarify(timeQuestion)}
        // Fully anchored weather intents; no arbitrary remainder of a conversation is sent.
        let patterns=[
            "^(?:please )?(?:(?:what(?:'s| is) |how(?:'s| is) )(?:the )?|(?:show me |show |check |tell me |give me )(?:the )?)?(?:weather(?: forecast)?|forecast|temperature|rain|snow|wind(?: speed)?)(?: like)?(?: (today|tomorrow|now|right now))? (?:in|for|at) (.+)$",
            "^(?:what will (?:the )?weather be(?: like)?|will it (?:rain|snow|be sunny|be cold|be hot)|is it (?:raining|snowing|windy|sunny|cold|hot)|how (?:hot|cold|windy) is it|what temperature is it)(?: (today|tomorrow|now|right now))? (?:in|for|at) (.+)$",
            "^(?:(?:7|seven)[ -]day (?:weather )?forecast|(?:weather )?forecast for (?:the )?next (?:7|seven) days) (?:in|for) (.+)$",
            "^(?:weather(?: forecast)?|forecast|temperature|rain|snow) (.+)$",
            "^(.+?) (?:weather(?: forecast)?|forecast|temperature)$"
        ]
        for (i,pat) in patterns.enumerated(){
            if let matches=match(text,pat){
                let raw=i<=1 ? matches[2]:matches[1]
                if i<=1,!matches[1].isEmpty {
                    let v=matches[1].lowercased()
                    let parsed:Horizon=v=="today" ? .today:v=="tomorrow" ? .tomorrow:.current
                    if horizon != .overview && horizon != parsed{return .clarify(timeQuestion)}
                    horizon=parsed
                }
                if i==2{horizon = .week}
                guard let (town,qualifiers)=place(raw) else{return .clarify(localityQuestion)}
                return .lookup(Query(town:town,qualifiers:qualifiers,horizon:horizon))
            }
        }
        if search(text,"^(?:please )?(?:(?:what(?:'s| is)|how(?:'s| is)) (?:the )?|(?:check|show me|tell me|give me) (?:the )?)?(?:weather(?: forecast)?|forecast|temperature)(?: like)?(?: (?:in|for|at) (?:my (?:location|area|town|city)|here|near me))?$") ||
           search(text,"^(?:will it (?:rain|snow)|is it (?:raining|snowing|sunny)|how (?:hot|cold) is it)(?: (?:here|near me))?$") {return .clarify(localityQuestion)}
        return .unrelated
    }

    struct Locations:Decodable { let results:[Place]? }
    struct Place:Decodable {
        let id:Int
        let name:String
        let latitude:Double,longitude:Double
        let country:String?,country_code:String?,admin1:String?,admin2:String?,admin3:String?,admin4:String?,timezone:String?
        var valid:Bool {
            !name.isEmpty && name.count<=100 && latitude.isFinite && longitude.isFinite &&
            (-90...90).contains(latitude) && (-180...180).contains(longitude)
        }
        var label:String {
            var seen=Set<String>();return [name,admin2,admin1,country].compactMap{$0}
                .filter{ !$0.isEmpty && $0.count<=100 && seen.insert(WeatherCore.norm($0)).inserted }.joined(separator:", ")
        }
        func qualifies(_ input:String)->Bool {
            let n=WeatherCore.norm(input)
            let aliases:[String:String]=["uk":"gb","u k":"gb","great britain":"gb","united kingdom":"gb","usa":"us","u s a":"us","united states":"us"]
            if let code=aliases[n] {return country_code?.lowercased()==code}
            return [country,country_code,admin1,admin2,admin3,admin4].compactMap{$0}.contains{WeatherCore.norm($0)==n}
        }
    }
    enum Choice {case one(Place),ambiguous([String]),none([String])}
    static func choose(_ query:Query,_ locations:Locations)->Choice {
        var ids=Set<Int>()
        let candidates=(locations.results ?? []).prefix(50).filter{$0.valid && ids.insert($0.id).inserted}
        let exact=candidates.filter{ candidate in norm(candidate.name)==norm(query.town) && query.qualifiers.allSatisfy{candidate.qualifies($0)} }
        if exact.count==1{return .one(exact[0])}
        let shortlist=Array((exact.isEmpty ? candidates.filter{candidate in query.qualifiers.allSatisfy{candidate.qualifies($0)}} : exact).prefix(5)).map{$0.label}
        if exact.isEmpty{return .none(shortlist)}
        return .ambiguous(shortlist)
    }
    static func weather(_ code:Int)->String {
        switch code {
        case 0:return "Clear sky";case 1:return "Mainly clear";case 2:return "Partly cloudy";case 3:return "Overcast"
        case 45,48:return "Fog";case 51,53,55:return "Drizzle";case 56,57:return "Freezing drizzle"
        case 61,63,65:return "Rain";case 66,67:return "Freezing rain";case 71,73,75,77:return "Snow"
        case 80,81,82:return "Rain showers";case 85,86:return "Snow showers";case 95:return "Thunderstorms"
        case 96,99:return "Thunderstorms with hail";default:return "Unrecognised weather code"
        }
    }
    struct Current:Decodable {
        let time:String
        let temperature_2m:Double?,apparent_temperature:Double?,weather_code:Int?,wind_speed_10m:Double?
    }
    struct Daily:Decodable {
        let time:[String]
        let weather_code:[Int?],temperature_2m_max:[Double?],temperature_2m_min:[Double?],precipitation_probability_max:[Double?]
        var valid:Bool {
            !time.isEmpty && time.count<=7 && Set(time).count==time.count &&
            time.allSatisfy{WeatherCore.search($0,"^\\d{4}-\\d{2}-\\d{2}$")} &&
            [weather_code.count,temperature_2m_max.count,temperature_2m_min.count,precipitation_probability_max.count].allSatisfy{$0==time.count}
        }
    }
    struct Forecast:Decodable {
        let timezone:String
        let current:Current?
        let daily:Daily
        let current_units:[String:String]
        let daily_units:[String:String]
    }
    private static func temp(_ d:Double?)->String {
        guard let d,d.isFinite,(-100...70).contains(d) else{return "unavailable"}
        return String(format:"%.1f°C",d)
    }
    static func format(_ query:Query,place:Place,forecast:Forecast,now:Date=Date())->String? {
        guard forecast.daily.valid, let zone=TimeZone(identifier:forecast.timezone),
              forecast.current_units["temperature_2m"]=="°C",forecast.current_units["apparent_temperature"]=="°C",
              forecast.current_units["wind_speed_10m"]=="mp/h",forecast.daily_units["temperature_2m_max"]=="°C",
              forecast.daily_units["temperature_2m_min"]=="°C",forecast.daily_units["precipitation_probability_max"]=="%" else{return nil}
        let date=DateFormatter();date.locale=Locale(identifier:"en_US_POSIX");date.calendar=Calendar(identifier:.gregorian);date.timeZone=zone;date.dateFormat="yyyy-MM-dd"
        let today=date.string(from:now)
        guard forecast.daily.time.first==today,forecast.daily.time==forecast.daily.time.sorted() else{return nil}
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=zone
        for (offset,day) in forecast.daily.time.enumerated(){
            guard let expected=calendar.date(byAdding:.day,value:offset,to:now),date.string(from:expected)==day else{return nil}
        }
        let localTime=DateFormatter();localTime.locale=Locale(identifier:"en_US_POSIX");localTime.calendar=Calendar(identifier:.gregorian);localTime.timeZone=zone;localTime.dateFormat="yyyy-MM-dd'T'HH:mm"
        var lines=["Weather for \(place.label) (local timezone: \(forecast.timezone))."]
        if query.horizon != .tomorrow {
            if let c=forecast.current,let stamp=localTime.date(from:c.time),abs(now.timeIntervalSince(stamp))<=7200,
               let code=c.weather_code,weather(code) != "Unrecognised weather code",temp(c.temperature_2m) != "unavailable" {
                var entry="Current model estimate at \(c.time.replacingOccurrences(of:"T",with:" ")): \(temp(c.temperature_2m)), \(weather(code).lowercased())."
                if temp(c.apparent_temperature) != "unavailable"{entry+=" Feels like \(temp(c.apparent_temperature))."}
                if let speed=c.wind_speed_10m,speed.isFinite,(0...400).contains(speed){entry+=" Wind \(String(format:"%.0f",speed)) mph."}
                lines.append(entry)
            }else{lines.append("Current model conditions unavailable or not fresh enough to report.")}
        }
        let d=forecast.daily
        let indices:[Int]
        switch query.horizon{
        case .current:indices=[]
        case .today:indices=[0]
        case .tomorrow:indices=d.time.count>1 ? [1]:[]
        case .week:indices=Array(d.time.indices)
        case .overview:indices=Array(d.time.indices.prefix(3))
        }
        if !indices.isEmpty {
            lines.append("Forecast (daily high / low, predicted weather, peak hourly precipitation chance):")
            for i in indices {
                let rain=d.precipitation_probability_max[i].flatMap{v in v.isFinite && (0...100).contains(v) ? String(format:"%.0f%%",v):nil} ?? "unavailable"
                let condition=d.weather_code[i].map(weather) ?? "unavailable"
                lines.append("• \(d.time[i]): \(temp(d.temperature_2m_max[i])) / \(temp(d.temperature_2m_min[i])), \(condition.lowercased()), precipitation chance \(rain).")
            }
        }else if query.horizon == .tomorrow{lines.append("Tomorrow's forecast is unavailable.")}
        lines.append("Source: Open-Meteo model forecasts (GeoNames locality lookup), not measured observations or official warnings. Forecasts can change.")
        return lines.joined(separator:"\n")
    }
}
