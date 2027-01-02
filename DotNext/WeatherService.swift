import Foundation

/// Personal, non-commercial weather answers; no keys, device location, stored history or arbitrary URL access.
enum WeatherService {
    private static func geocodeURL(_ town:String)->URL? {
        var u=URLComponents(string:"https://geocoding-api.open-meteo.com/v1/search")
        u?.queryItems=[URLQueryItem(name:"name",value:town),URLQueryItem(name:"count",value:"50"),URLQueryItem(name:"language",value:"en"),URLQueryItem(name:"format",value:"json")]
        return u?.url
    }
    private static func forecastURL(_ place:WeatherCore.Place)->URL? {
        guard place.valid else{return nil}
        var u=URLComponents(string:"https://api.open-meteo.com/v1/forecast")
        u?.queryItems=[
            URLQueryItem(name:"latitude",value:String(format:"%.5f",locale:Locale(identifier:"en_US_POSIX"),place.latitude)),
            URLQueryItem(name:"longitude",value:String(format:"%.5f",locale:Locale(identifier:"en_US_POSIX"),place.longitude)),
            URLQueryItem(name:"current",value:"temperature_2m,apparent_temperature,weather_code,wind_speed_10m"),
            URLQueryItem(name:"daily",value:"weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name:"timezone",value:"auto"),URLQueryItem(name:"forecast_days",value:"7"),
            URLQueryItem(name:"temperature_unit",value:"celsius"),URLQueryItem(name:"wind_speed_unit",value:"mph")
        ]
        return u?.url
    }
    private static func get<T:Decodable>(_ url:URL,_ type:T.Type) async throws->T {
        var r=URLRequest(url:url);r.httpMethod="GET";r.setValue("application/json",forHTTPHeaderField:"Accept")
        let (data,response)=try await DotService.request(r)
        guard response.statusCode==200 else{
            if response.statusCode==429{throw DotError.message("The free weather service is rate limited. Try again later.")}
            throw DotError.message("Weather provider unavailable (HTTP \(response.statusCode)).")
        }
        guard data.count<=500_000 else{throw DotError.message("Weather response exceeded its safety limit.")}
        do{return try JSONDecoder().decode(type,from:data)}
        catch{throw DotError.message("Weather service returned an incomplete or unexpected response.")}
    }
    static func answer(_ question:String) async throws -> (String,[Source])? {
        let query:WeatherCore.Query
        switch WeatherCore.request(question){
        case .unrelated:return nil
        case .clarify(let prompt):return (prompt,[])
        case .lookup(let value):query=value
        }
        guard let url=geocodeURL(query.town) else{throw DotError.message("Could not form a valid locality lookup.")}
        let locations=try await get(url,WeatherCore.Locations.self)
        let place:WeatherCore.Place
        let explanation:String
        switch WeatherCore.choose(query,locations){
        case .one(let match):place=match;explanation="Resolved to "+match.label+"."
        case .ambiguous(let names):
            let options=names.joined(separator:"; ")
            let source=Source(title:"Open-Meteo / GeoNames locality lookup",url:url.absoluteString,excerpt:"Multiple matching places: "+options,checked:Date())
            return ("There are several places named \(query.town): \(options). Which country or region do you mean?",[source])
        case .none(let names):
            let options=names.joined(separator:"; ")
            let message=options.isEmpty ? "No exact matching locality. Check the spelling or specify another town and country." : "No exact matching locality. Possible results: "+options+". Which place did you mean?"
            let source=Source(title:"Open-Meteo / GeoNames locality lookup",url:url.absoluteString,excerpt:message,checked:Date())
            return (message,[source])
        }
        guard let api=forecastURL(place) else{throw DotError.message("Could not form a valid forecast request.")}
        let forecast=try await get(api,WeatherCore.Forecast.self)
        let now=Date()
        guard let text=WeatherCore.format(query,place:place,forecast:forecast,now:now) else{throw DotError.message("Weather data failed date, timezone or unit checks. Try again later.")}
        let geo=Source(title:"Open-Meteo / GeoNames locality lookup",url:url.absoluteString,excerpt:explanation,checked:now)
        let weather=Source(title:"Open-Meteo forecast · model data",url:api.absoluteString,excerpt:String(text.prefix(1500)),checked:now)
        return (text,[weather,geo])
    }
}
