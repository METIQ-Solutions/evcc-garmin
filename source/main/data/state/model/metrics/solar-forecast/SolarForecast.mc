import Toybox.Lang;

// Classes in this folder represent the current state of an evcc site
// They implement both the parsing of the JSON dictionary received
// as web response, as well as serializing in a JSON dictionary with
// the same structure for persiting the state in storage

// Class to represent the solar forecast
(:glance) 
class SolarForecast {
    private const FORECAST_DAYS = "days";
    private const FORECAST_ENERGY = "energy";
    private const FORECAST_SCALE = "scale";

    private var _scale as Float;
    function getScale() as Float { return _scale; }

    // Energy per forecast day in Wh, starting with today.
    // The number of entries follows the forecast horizon.
    private var _energy as Array<Float> = new Array<Float>[0];
    function getEnergy() as Array<Float> { return _energy; }

    function initialize( solarForecast as JsonAdapter ) {
        var scale = solarForecast.getFloatOrNull( FORECAST_SCALE );
        _scale = scale != null ? scale : 1.0;
        var days = solarForecast.getArrayOrNull( FORECAST_DAYS );
        if( days != null ) {
            for( var i = 0; i < days.size(); i++ ) {
                _energy.add( days[i].getFloat( FORECAST_ENERGY ) );
            }
        }
    }
}
