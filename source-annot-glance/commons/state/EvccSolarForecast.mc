import Toybox.Lang;

// Classes in this folder represent the current state of an evcc site
// They implement both the parsing of the JSON dictionary received
// as web response, as well as serializing in a JSON dictionary with
// the same structure for persiting the state in storage

// Class to represent the solar forecast
(:glance :exclForMemoryLow) 
class EvccSolarForecast {
    // Maximum number of forecast days the app can display
    private const MAX_DAYS = 3;

    private const FORECAST_SOLAR_DETAILS = "solarDetails";
    private const FORECAST_DAYS = "days";
    private const FORECAST_ENERGY = "energy";
    private const FORECAST_SCALE = "scale";

    private var _hasForecast as Boolean = false;
    function hasForecast() as Boolean { return _hasForecast; }
    private var _scale as Float?;
    function getScale() as Float { return _scale != null ? _scale : 1.0; }

    // Energy per forecast day in Wh, starting with today.
    // Only days with data are included.
    private var _energy as Array<Float> = new Array<Float>[0];
    function getEnergy() as Array<Float> { return _energy; }

    function initialize( forecast as JsonContainer ) {
        var details = forecast[FORECAST_SOLAR_DETAILS] as JsonContainer?;
        if( details == null ) {
            return;
        }
        _scale = toFloatOrNull( details[FORECAST_SCALE] );
        var days = details[FORECAST_DAYS] as Array?;
        if( days != null ) {
            for( var i = 0; i < days.size() && i < MAX_DAYS; i++ ) {
                var day = days[i] as JsonContainer?;
                var energy = day != null ? toFloatOrNull( day[FORECAST_ENERGY] ) : null;
                if( energy != null ) {
                    _energy.add( energy );
                    _hasForecast = true;
                }
            }
        }
    }

    function serialize() as JsonContainer { 
        var forecast = {} as JsonContainer;
        if( _hasForecast ) {
            var days = new Array<JsonContainer>[0];
            for( var i = 0; i < _energy.size(); i++ ) {
                days.add( { FORECAST_ENERGY => _energy[i] } as JsonContainer );
            }
            var details = {} as JsonContainer;
            details[FORECAST_SCALE] = _scale;
            details[FORECAST_DAYS] = days;
            forecast.put( FORECAST_SOLAR_DETAILS, details );
        }
        return forecast;
    }

    // The numeric values in the JSON response may have different types:
    // integral values are Numbers, decimals are Floats or Doubles.
    // Values that are not numeric are treated as missing.
    private function toFloatOrNull( value as Object? ) as Float? {
        if( value instanceof Float ) {
            return value as Float;
        } else if( value instanceof Number ) {
            return ( value as Number ).toFloat();
        } else if( value instanceof Double ) {
            return ( value as Double ).toFloat();
        }
        return null;
    }
}