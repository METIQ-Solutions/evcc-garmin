import Toybox.Lang;
import Toybox.WatchUi;
import Toybox.Application.Properties;
import Toybox.Time;
import Toybox.PersistedContent;

// The interface to be implemented by objects passed in as callbacks
typedef WebRequestCallback as interface {
    function onStateUpdate() as Void;
};

// The data type of Communications.makeWebRequest callbacks.
// Since SDK 9.3, the compiler requires the callback parameter type to match
// the expected parameter type of makeWebRequest exactly. That union contains
// ByteArray, so it must be part of the callback signature. This means the
// type check requires SDK 9.3 or newer.
typedef WebResponseData as Dictionary or String or PersistedContent.Iterator or ByteArray or Null;

// The state request manages the HTTP request to the evcc instance.

// - It has a makeRequest function for making a request
// - It makes the result (a state or an error) available.
//   The result is made available as JSON only, not as EvccState
// - Once a web response arrives, it calls only the first registered callback,
//   which is the background service
// - parsing the JSON into an EvccState object
// - a function to load an initial state from storage
// - accessors that are only required by UI components
// - for devices with standard memory additional JQ filters 
// - additional callback logic for multiple callbacks and
//   calling WatchUi.requestUpdate
// - persisting the EvccState object via the StateStore

(:glance) 
class WebRequest {
    
    // Other classes can register callback methods that will 
    // be called whenever a new web response is received
    private var _callbacks as Array<WebRequestCallback> = [];

    // How long a state is valid
    private var _dataExpiry as Number;

    private var _error as Boolean = false;
    private var _errorMessage as String = "";
    private var _errorCode as String = "";

    private var _hasCurrentState as Boolean = false;

    // How often the state should be requested
    private var _refreshInterval as Number;

    // Instance of the state store for persisting the state
    private var _stateStore as StateStore;

    private var _siteIndex as Number;


    // Constructor
    public function initialize( siteIndex as Number ) {
        _siteIndex = siteIndex;
        _refreshInterval = Properties.getValue( Constants.PROPERTY_REFRESH_INTERVAL ) as Number;
        _dataExpiry = Properties.getValue( Constants.PROPERTY_DATA_EXPIRY ) as Number;
        _stateStore = new StateStore( siteIndex );
    }


    // If there was a web request error, throw an exception
    public function checkForError() as Void {
        if( _error ) {
            throw new WebRequestException( _errorMessage, _errorCode );
        }
    }

    // Current state is true if either data from storage that is within the
    // expiry time has been loaded, or a web response has been received
    // also an error is counted as current state
    public function hasCurrentState() as Boolean { return _hasCurrentState; }

    // hasState is true if a state is available, even if it is expired
    public function hasState() as Boolean { return _stateStore.getStateFromMemory() != null; }

    // Accessor for error case
    public function getErrorMessage() as String { return _errorMessage; }
    public function getErrorCode() as String { return _errorCode; }

    // Accessor for refresh interval
    public function getRefreshInterval() as Number { return _refreshInterval; }

    // Accessor for the site index
    public function getSiteIndex() as Number { return _siteIndex; }

    // Accessor for the state
    public function getState() as EvccState { return _stateStore.getStateFromMemory() as EvccState; }

    // True if an error has occured
    public function hasError() as Boolean { return _error; }

    // Indicates to the parent class that a previousy valid state is available and
    // therefore errors do not yet need to be reported
    public function hasPreviousValidState() as Boolean { 
        var state = _stateStore.getStateFromMemory();
        return 
            state != null && Time.now().compare( state.getTimestamp() ) <= _dataExpiry; 
    }


    // This is used only after the initial loadInitialState for the
    // active site. The first callback is the main view, and for the
    // active site the pre-rendering is anyway then done in the
    // first onUpdate
    public function invokeAllCallbacksButFirst() as Void {
        // Logger.debug( "WebRequest: invoking callbacks except first" );
        for( var i = 1; i < _callbacks.size(); i++ ) {
            _callbacks[i].onStateUpdate();
        }
    }


    public function invokeCallbacks() as Void {
        // Logger.debug( "WebRequest: invoking callbacks" );
        if( _callbacks.size() == 0 ) {
            // If not callbacks are registered, we request a screen update from WatchUi
            // Note that the background task has to register a callback, otherwise
            // this call would trip an error
            WatchUi.requestUpdate();
        } else {
            for( var i = 0; i < _callbacks.size(); i++ ) {
                // Logger.debug( "WebRequest: invoking callback " + (i+1) + "/" + _callbacks.size() );
                _callbacks[i].onStateUpdate();
            }
        }
    }


    // Loads the initial state from storage
    // If none is available or it is outdated, makes an immediate web request
    // Exceptions occuring in this method are not thrown, but instead the
    // error flag and error message of this state request is set.
    public function loadInitialState() as Void {
        // Logger.debug("WebRequest: loadInitialState site=" + _siteIndex );

        var state = null;

        // We use two try/catch blocks, because even when
        // loading the state from storage fails, we
        // still want to start the web request.

        // Only when this state request is started we load the state data
        // We cannot load the state in initialize, because on some devices,
        // there is not enough memory for having all the states in memory
        try {
            state = _stateStore.getStateFromStorage();
        } catch( ex ) {
            _error = true;
            var errorMessage = ex.getErrorMessage();
            _errorMessage = errorMessage != null ? errorMessage : "Unknown error when loading state from storage.";
        }
        
        try {
            // If no stored data is found a request is made immediately
            if( state == null ) {
                // Logger.debug( "WebRequest: no stored data found");
                makeRequest(); 
            } else { 
                var dataAge = Time.now().compare( state.getTimestamp() );
                // If the persisted data is older than the expiry time it is not used and a request is made immediately
                if( dataAge > _dataExpiry ) {
                    // Logger.debug( "WebRequest: stored data too old!" ); 
                    makeRequest(); 
                } else { 
                    // otherwise the data is used, but if it is older than refreshInterval, a request is made immediately^
                    // if the device is using tiny glance, then also a request is made immediately, because the data obtained by
                    // the tiny glance may be incomplete due to memory restrictions in the tiny glance's background service. 
                    // Logger.debug( "WebRequest: using stored data" );
                    _hasCurrentState = true;
                    if( dataAge > _refreshInterval ) {
                        makeRequest(); 
                    }
                }
            }
        } catch( ex ) {
            _error = true;
            var errorMessage = ex.getErrorMessage();
            _errorMessage = "Failed to initiate web request" + ( errorMessage != null ? ": " + errorMessage : "." );
        }
    }


    // Make the web request
    // For some reason this function shows scope errors when compiling
    // with SDK >= 8.2. Therefore we disable the scope check.
    (:typecheck([disableGlanceCheck]))
    public function makeRequest() as Void {
        // Logger.debug( "WebRequest: makeRequest site=" + _siteIndex );
        var siteConfig = new SiteConfig( _siteIndex );

        var url = siteConfig.getUrl() + "/api/state";
        
        // Our JQ filter is already too long for Postman, so we omit it,
        // since the Postman mock would ignore it anyway
        var parameters = siteConfig.isMock() ? {} : { "jq" => EVCC_JQ_FILTER };

        // Logger.debug( JQ );
        
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };

        // Add basic authentication
        if( siteConfig.needsBasicAuth() ) {
            options[:headers] = { 
                "Authorization" => "Basic " + StringUtil.encodeBase64( Lang.format( "$1$:$2$", [siteConfig.getUser(), siteConfig.getPassword() ] ) )
            };
        }

        Communications.makeWebRequest( url, parameters, options, method(:onReceive) );
        // Logger.debug("WebRequest: makeRequest done" );
    }


    // Receive the data from the web request
    // For some reason this function shows scope errors when compiling
    // with SDK >= 8.2. Therefore we disable the scope check.
    (:typecheck([disableGlanceCheck]))
    public function onReceive( responseCode as Number, data as WebResponseData ) as Void {
        // Logger.debug("WebRequest: onReceive site=" + _siteIndex );
        _hasCurrentState = true;
        _error = false; _errorMessage = ""; _errorCode = "";
        
        try {
            if( responseCode == 200 ) {
                if( data instanceof Dictionary ) {
                    _stateStore.setState( data as JsonObject );
                } else if( data instanceof String ) {
                    _errorMessage = "Unexpected response: " + data;
                    _error = true;
                } else {
                    _errorMessage = "Unexpected response: content is not a JSON object";
                    _error = true;
                }
            // To mask temporary errors because of instable connections, we report
            // errors only if the data we have now has expired, otherwise we continue
            // to display the existing data
            } else if( ! hasPreviousValidState() ) {
                _error = true;
                if ( responseCode == -104 ) {
                    _errorMessage = "No phone"; _errorCode = "";
                } else {
                    _errorMessage = "Request failed"; _errorCode = responseCode.toString();
                    // Logger.debug("WebRequest: request failed" );
                }
            }
        } catch( ex ) {
            var errorMessage = ex.getErrorMessage();
            _errorMessage = errorMessage != null
                            ? errorMessage
                            : "Response processing failed due to an unexpected error.";
            _error = true;
        }

        // Trigger the callback logic
        invokeCallbacks();

        // Logger.debug("WebRequest: onReceive done" );
    }


    // Register a callback
    public function registerCallback( callback as WebRequestCallback ) as Void {
        _callbacks.add( callback );
    }


    // Unregister a callback
    public function unregisterCallback( callback as WebRequestCallback ) as Void {
        // Logger.debug( "WebRequest: unregistering callback" );
        // Not being registered is not an error, for example if the view has
        // been registered with a different request or has been disposed twice.
        // In that case the removal is simply a no-op.
        _callbacks.remove( callback );
    }

}