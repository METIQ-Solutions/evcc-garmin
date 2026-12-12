import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;
import Toybox.Timer;
import Toybox.Application.Properties;
import Toybox.Math;

/* Base view class for all views that display data derived from a site state.
 *
 * It manages the position of a view within the main view carousel, references
 * to potential child views, and optional view variants.
 *
 * Views are organized in a hierarchical carousel structure:
 * - The top level consists of a carousel of primary views.
 * - Each view may define a set of child views. When such a view is selected,
 *   a secondary carousel is opened to navigate those child views.
 * - Alternatively, a single carousel position may contain multiple view
 *   variants. These are stored as an array and can be cycled
 *   through using the select action. An indicator visualizes the current option.
 *
 * In addition to structural responsibilities, this class renders the common
 * UI shell, including header, logo, page indicator, and enter indicator.
 *
 * Subclasses are responsible for providing the actual content, which is
 * requested and rendered by this base class.
 *
 * The class also handles updates from state requests. Upon receiving new data,
 * it triggers a content refresh, either synchronously or asynchronously,
 * depending on the context, again delegating content generation to subclasses.
 */

// Type for arrays of site views
typedef SiteViewList as Array<EvccSiteViewBase>;
// Type for the view carousel
typedef SiteViewCarouselItem as EvccSiteViewBase or SiteViewList;
typedef SiteViewCarousel as Array<SiteViewCarouselItem>;

class EvccSiteViewBase extends WatchUi.View {

    // Options for constructor
    typedef Options as {
        :views as SiteViewCarousel, 
        :parentView as EvccSiteViewBase?, 
        :siteIndex as Number,
        :pageIndex as Number?,
        :optionIndex as Number?
    };

    // Constructor
    // Part of the constructor has to be duplicated, since initialization of non-null members can
    // only be done in the constructor, not in in another function 
    protected function initialize( options as Options ) {
        // Logger.debug("WidgetSiteBase: initialize");
        View.initialize();

        _siteIndex = options[:siteIndex] as Number;
        _parentView = options[:parentView] as EvccSiteViewBase;
        _sameLevelViews = options[:views] as SiteViewCarousel;

        var pageIndex = options[:pageIndex];
        if( pageIndex instanceof Number ) {
            _pageIndex = pageIndex;
        }

        var optionIndex = options[:optionIndex];
        if( optionIndex instanceof Number ) {
            _variantIndex = optionIndex;
        }

        // This part is special for pre-rendering
        // For pre-rendering, the state request should not just call WatchUi.requestUpdate, but
        // instead should trigger a callback to all views related to the state. Therefore
        // each view registers a callback with the corresponding state request.
        // We register with the state request for callbacks
        getWebRequest().registerCallback( self );
        
        // For content and shell, we instantiate the versions
        // working with tasks. Updating all views needs a lot of resources and
        // would block user input, if it is not split up in small tasks that
        // are executed by the task queue (which allows user input to be processed
        // between each task).
        _shell = new SiteShellPreRenderer( self );
        _content = new SiteContentPreRenderer( self );
    }

    // Functions to access the index and state request for the site of this view
    private var _siteIndex as Number;
    public function getSiteIndex() as Number { return _siteIndex; }
    // If view pre-rendering is active, we need to immediately redraw
    // the content in case the site index changes
    protected function setSiteIndex( siteIndex as Number ) as Void { 
        if( _siteIndex != siteIndex ) {
            _siteIndex = siteIndex;
            _exceptionHandler.clearException();
            prepareImmediately();
        }
    }
    
    public function getWebRequest() as WebRequest { 
        return WebRequestRegistry.getWebRequest( _siteIndex ); 
    }

    // Organization of views

    // Parent view
    private var _parentView as EvccSiteViewBase?;
    function getParentView() as EvccSiteViewBase? { return _parentView; }

    // Other views on the same level
    private var _sameLevelViews as SiteViewCarousel;
    private var _pageIndex as Number = 0; // index of this view in the array
    public function getSameLevelViews() as SiteViewCarousel { return _sameLevelViews; }
    public function getSameLevelViewCount() as Number { return _sameLevelViews.size(); }
    public function showPageIndicator() as Boolean { return _sameLevelViews.size() > 1; }
    public function getPageIndex() as Number { return _pageIndex; }
    public function setPageIndex( pageIndex as Number ) as Void { _pageIndex = pageIndex; }

    // Views on the lower level
    private var _lowerLevelViews as SiteViewCarousel = new SiteViewCarousel[0];
    public function addLowerLevelViews( views as SiteViewCarousel ) as Void { _lowerLevelViews.addAll( views ); }
    public function getLowerLevelViews() as SiteViewCarousel { return _lowerLevelViews; }
    public function showSelectIndicator() as Boolean { return _lowerLevelViews.size() > 0; }

    // Returns the entry of the carousel this view belongs to.
    // The page index may be out of bounds temporarily: a view that is created
    // while the carousel is being re-assembled gets its final index assigned
    // only when it is added, and views that have been removed from the
    // carousel may still receive state updates before they are disposed.
    private function getCarouselItem() as SiteViewCarouselItem? {
        if( _pageIndex < 0 || _pageIndex >= _sameLevelViews.size() ) {
            return null;
        }
        return _sameLevelViews[_pageIndex];
    }

    // Variants of this view
    private var _variantIndex as Number = 0;
    public function getVariantCount() as Number {
        var view = getCarouselItem();
        if( view instanceof Array ) {
            return view.size();
        } else {
            return 0;
        }
    }
    public function getVariantIndex() as Number { return _variantIndex; }
    public function showVariantIndicator() as Boolean { return getCarouselItem() instanceof Array; }
    
    // Definition of the content area, see ContentArea further above for details
    private var _ca as ContentArea = new ContentArea();
    public function getContentArea() as ContentArea { return _ca; }

    // Below some functions to be overriden by the implementations of this class,
    // to define the behavior and provide content

    // Function to be overriden to add a page title/icon to the view
    public function getPageIcon() as IconBlock? { return null; }
    public function getPageTitle() as TextBlock? { return null; }

    // Decide whether the content shall be limited by
    // height and/or width. Default is height only
    // Implementations can decide based on their content
    public function limitHeight() as Boolean { return true; }
    public function limitWidth() as Boolean { return false; }

    // To be set to true if the view should act as glance,
    // i. e. shows a single site for the widget carousel in
    // watches that do not support glances. See EvccApp for
    // details
    public function actsAsGlance() as Boolean { return false; }

    // Function to be overriden to add content to the view
    public function addContent( block as VerticalBlock, calcDc as EvccDcInterface ) as Void {}

    // Function to allow debug output state the type of view
    (:debug) private function getType() as String {
        if( self instanceof SolarForecastView ) {
            return "forecast";
        } else if( self instanceof MainView ) {
            return "main";
        } else if( self instanceof StatisticsView ) {
            return "statistics";
        }
        return "unknown";
    }
    (:release) private function getType() as String {
        return "";
    }

    public function addLoading( block as VerticalBlock, calcDc as EvccDcInterface ) as Void {
        block.addText( "Loading ..." );
        // Always vertically center the Loading message
        getContentArea().y = calcDc.getHeight() / 2;        
    }

    private var _isActiveView as Boolean = false;
    function onShow() as Void { 
        _isActiveView = true; 
        WebRequestRegistry.setActiveSite( _siteIndex );
    }
    function onHide() as Void { _isActiveView = false; }
    public function isActiveView() as Boolean {
        return _isActiveView;
    }

    private var _content as SiteContentPreRenderer;
    private var _shell as SiteShellPreRenderer;

 
    // The dispose function must be called when a view is not needed
    // anymore. It unregisters the callback with the state request,
    // and switches to the first view in the carousel if disposed
    // view is currently being displayed.
    private var _isDisposed as Boolean = false;
    public function dispose() as Void { 
        // Logger.debug( "EvccSiteViewBase.dispose" );
        if( _isDisposed ) {
            return;
        }
        getWebRequest().unregisterCallback( self );
        // Tasks already queued for this view must not be executed anymore.
        // They would prepare the shell of a view that is not part of the
        // carousel anymore, which can fail when accessing the carousel.
        removeTasks();
        _isDisposed = true;
        /*
        if( _isActiveView ) {
            var delegate = ViewStack.getCurrentView()[1];
            if( delegate instanceof SiteCarouselDelegate ) {
                // Logger.debug( "EvccSiteViewBase.dispose: view is active, switching to first view." );
                delegate.switchToFirstOrParent();
            }
        }
        */    
    }
    public function isDisposed() as Boolean {
        return _isDisposed;
    }

    private function removeTasks() as Void {
        TaskQueue.getInstance().removeByTaskExceptionState( getTaskExceptionState() );
    }

    // The callback function for state changes
    // It is called initially when a current state is loaded from storage,
    // and after that whenever a new web response is received
    public function onStateUpdate() as Void {
        // Logger.debug( "WidgetSiteBase: onStateChange " + getType() + " site=" + _siteIndex );
        if( _isActiveView && ! _content.alreadyHasRealContent() ) {
            // In the case that we are active and have not received 
            // any "real" content yet (in other words: are showing "Loading..."),
            // we do not want to loose them and prepare the content right away, without
            // using the task queue
            try {
                prepareImmediately();
            } catch( ex ) {
                getTaskExceptionState().registerException( ex );
                WatchUi.requestUpdate();
            }
        } else {
            // If we already had "real" content, we prepare via the task queue,
            // for better responsiveness to user input
            try {
                prepareByTasks();
            } catch( ex ) {
                getTaskExceptionState().registerException( ex );
            }
        }
    }
    // Prepare shell and content without task qeueu
    function prepareImmediately() as Void {
        // Logger.debug("WidgetSiteBase: prepareImmediately " + getType() + " site=" + _siteIndex );
        var dcStub = DcStub.getInstance();
        _shell.prepare( dcStub );
        _content.assemble( dcStub );
        _content.prepare();
        // This function is only called when we are the active view, 
        // so we can always trigger the update of the screen
        WatchUi.requestUpdate();
        // When we have pre-rendered everything here, we can invalidate
        // any scheduled pre-rendering tasks
        removeTasks();
    }
    // Prepare shell and content via the task queue    
    function prepareByTasks() as Void {
        // Logger.debug("WidgetSiteBase: prepareByTasks " + getType() + " site=" + _siteIndex );
        _shell.queueTasks();
        _content.queueTasks();
        // Only if we are the active view, we request an update of the screen
        if( _isActiveView ) {
            TaskQueue.getInstance().add( new RequestUpdateTask( self ) );
        }
    }

    private var _exceptionHandler as TaskExceptionState = new TaskExceptionState();
    public function getTaskExceptionState() as TaskExceptionState { return _exceptionHandler; }
    
    // Update the screen
    function onUpdate( dc as Dc ) as Void {
        try {
            // Logger.debug("WidgetSiteBase: onUpdate " + getType() + " site=" + _siteIndex );
            WidgetUiHelper.clearDc( dc );
            _exceptionHandler.checkForException();
            _shell.drawHeaderAndLogo( dc, false ); // false to keep the header/logo in memory
            _content.draw( dc );
            _shell.drawIndicators( dc );

            // Code for drawing visual alignment grid 
            /*
            dc.setPenWidth( 1 );
            dc.drawCircle( dc.getWidth() / 2, dc.getHeight() / 2, dc.getWidth() / 2 );
            dc.drawRectangle( _ca.x - _ca.width / 2, _ca.y - _ca.height / 2, _ca.width, _ca.height );
            dc.drawLine( _ca.x - _ca.width / 2, _ca.y, _ca.x + _ca.width / 2, _ca.y );
            */
            
            /*
            _updateCounter++;
            if( _updateCounter > 2 ) {
                var timer = new Toybox.Timer.Timer();
                timer.start( method( :testTimer ), 50, false );
            }
            // Logger.debug("WidgetSiteBase: onUpdate completed for " + getType() + " site=" + _siteIndex );
            */
        } catch ( ex ) {
            try {
                // First we try to draw the exception with
                // the shell ...
                WidgetUiHelper.clearDc( dc );
                _shell.drawHeaderAndLogo( dc, false );
                ErrorView.drawWidgetError( ex, dc );
                _shell.drawIndicators( dc );
            } catch ( anotherex ) {
                // ... and if that causes another exception,
                // we just draw the (original) exception
                WidgetUiHelper.clearDc( dc );
                ErrorView.drawWidgetError( ex, dc );
            }
        }
    }

}