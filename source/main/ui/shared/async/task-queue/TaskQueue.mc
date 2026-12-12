import Toybox.Lang;
import Toybox.Timer;

// CIQ apps are single-threaded and implement a kind of event queue,
// in which events such as user input, timers or web responses are processed.
// During the processing of an event others are blocked, which is especially
// noticable with processing of user input being delayed.
// Larger tasks should therefore be split into smaller ones and be processed
// separately, with room inbetween to execute user inputs.
// This task queue supports that. Tasks can be added to the queue and between 
// each task and the next, there will be a timer, which basically ends
// the current event processing and allows other events in the CIQ queue to
// be processed

// For error handling, each task has to come with an associated exception handler
// - If an exception occurs when executing the task, it will be registered with
//   that exception handler.
// - Tasks whose exception handler already has an exception will not be added
//   to the queue.
// - Tasks whose exception handler already has an exception will not be executed

// This way, each view can instantiate their own exception handler and access
// exceptions that happened during the execution of its tasks.
// If an error affects only a subset of views, the others will continue to work

class TaskQueue {

    // The event queue is a Singleton
    private static var _instance as TaskQueue?;
    public static function getInstance() as TaskQueue {
        if( _instance == null ) { _instance = new TaskQueue(); }
        return _instance as TaskQueue;
    }
    // Constructor is needed only to declare it private, to ensure
    // it can not be instantiated from the outside
    private function initialize() {}

    // Tasks are added as Task objects
    private var _tasks as Array<Task> = new Array<Task>[0];
    
    // The timer that controls the task execution
    private var _timer as Timer.Timer = new Timer.Timer();
    
    // Starts the timer for executing tasks
    private function startTimer() as Void {
        _timer.start( method( :executeTask ), 50, false );
    }

    // Determines if the task list ist empty
    public function isEmpty() as Boolean { return _tasks.size() == 0; }

    // Add a task
    public function add( task as Task ) as Void {
        // If the exception handler associated with the task
        // already has an exception, the task will be ignored
        if( ! task.getTaskExceptionState().hasException() ) {
            _tasks.add( task );
            // If there were no tasks in the queue, start the timer
            if( _tasks.size() == 1 ) {
                // Logger.debug( "TaskQueue: Starting timer" );
                startTimer();
            }
            // Logger.debug( "TaskQueue: add " + _tasks.size() );
        }
    }

    // Add a task to the front of the queue, for cases where a task
    // should skip the line and be executed at the next opportunity
    public function addToFront( task as Task ) as Void {
        // If the exception handler associated with the task
        // already has an exception, the task will be ignored
        if( ! task.getTaskExceptionState().hasException() ) {
            var tasks = new Array<Task>[0];
            tasks.add( task );
            if( _tasks.size() > 0 ) {
                tasks.addAll( _tasks );
            } else {
                // Logger.debug( "TaskQueue: Starting timer" );
                startTimer();
            }
            _tasks = tasks;
            // Logger.debug( "TaskQueue: addToFront 1/" + _tasks.size() );
        }
    }

    // Executes the task next in the queue and then
    // if there are remaining tasks, start the timer again
    public function executeTask() as Void {
        // Logger.debug( "TaskQueue: executing task 1/" + _tasks.size() + " ..." );
        var task = _tasks[0];
        // If the exception handler associated with the task
        // already has an exception, the task will not be executed
        if( ! task.getTaskExceptionState().hasException() ) {
            try {
                task.invoke();
            } catch ( ex ) {
                // Any exception occuring will be registered with the
                // exception handler associated with this task
                // Logger.debug( "TaskQueue: registering exception" );
                task.getTaskExceptionState().registerException( ex );
            }
        }
        _tasks.remove( task );
        if( _tasks.size() > 0 ) {
            // Logger.debug( "TaskQueue: starting timer" );
            startTimer();
        }
    }
    
    // Function to remove all tasks associated with an exception handler
    public function removeByTaskExceptionState( eh as TaskExceptionState ) as Void {
        // Logger.debug( "TaskQueue: removing tasks by error handler" );
        // Iterate backwards, since removing an entry shifts all following ones
        for( var i = _tasks.size() - 1; i >= 0; i-- ) {
            if( _tasks[i].getTaskExceptionState() == eh ) {
                _tasks.remove( _tasks[i] );
            }            
        }
        if( _tasks.size() == 0 ) {
            // Logger.debug( "TaskQueue: stopping timer" );
            _timer.stop();
        }
    }
}
