package internal

import (
	"testing"
)

func useProvider(t *testing.T, p Provider) {
	t.Helper()
	saved := CurrentProvider
	CurrentProvider = p
	t.Cleanup(func() { CurrentProvider = saved })
}

func useConfig(t *testing.T, cfg *Config) {
	t.Helper()
	saved := GetGlobalConfig()
	SetGlobalConfig(cfg)
	t.Cleanup(func() { SetGlobalConfig(saved) })
}
