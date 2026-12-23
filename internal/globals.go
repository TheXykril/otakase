package internal

// globalLogFile is where Log writes; empty until main has read the config.
var globalLogFile string

// SetGlobalLogFile points the debug log at path.
func SetGlobalLogFile(path string) { globalLogFile = path }

// GetGlobalLogFile is the debug log's path.
func GetGlobalLogFile() string { return globalLogFile }
