package internal

import (
	"errors"
	"testing"
)

func TestProviderFailureKindClassification(t *testing.T) {
	cases := []struct {
		name    string
		failure providerFailure
		want    failureKind
	}{
		{"clean miss", providerFailure{provider: "nyaa", err: errors.New(`no results for "demo"`)}, failureNoResults},
		{"dead host", providerFailure{provider: "nyaa", err: errors.New(`Post "https://nyaa.live/anime/filter": EOF`)}, failureUnreachable},
		{"timeout", providerFailure{provider: "kickassanime", err: errors.New("context deadline exceeded")}, failureUnreachable},
		{"never finished", providerFailure{provider: "kickassanime", timedOut: true}, failureUnreachable},
		{"maintenance", providerFailure{provider: "anizone", err: errors.New("anizone.to is under maintenance")}, failureUnreachable},
		{"cloudflare", providerFailure{provider: "kickassanime", err: errors.New("Cloudflare challenge")}, failureUnreachable},
		{"switched off", providerFailure{provider: "anikoto", err: errors.New(`provider "anikoto" is disabled: ...`)}, failureDisabled},
		{"odd answer", providerFailure{provider: "nyaa", err: errors.New("could not decode search response")}, failureOther},
	}

	for _, tc := range cases {
		if got := tc.failure.kind(); got != tc.want {
			t.Fatalf("%s: kind = %v, want %v", tc.name, got, tc.want)
		}
	}
}
