package internal

import (
	"testing"
)

func TestExtractOAuthCodeFromInput(t *testing.T) {
	t.Parallel()

	cases := []struct {
		input, state string
		want         string
		wantErr      string
	}{
		{input: "http://localhost:8123/oauth/callback?code=test-code&state=expected", state: "expected", want: "test-code"},
		{input: "http://localhost:8123/oauth/callback?code=test-code", state: "expected", want: "test-code"},
		{input: "http://localhost:8123/oauth/callback?code=test-code&state=wrong", state: "expected", wantErr: "callback state does not match the pending login"},
		{input: "http://localhost:8123/oauth/callback?code=test-code&state=other", want: "test-code"},
		{input: "http://localhost:8123/oauth/callback?state=expected", state: "expected", wantErr: "callback URL does not include an authorization code"},
		{input: "?code=from-query&state=expected", state: "expected", want: "from-query"},
		{input: "code=from-query&state=wrong", state: "expected", wantErr: "callback state does not match the pending login"},
		{input: "  raw-code \n", state: "expected", want: "raw-code"},
		{input: "   ", wantErr: "empty callback input"},
	}
	for _, tc := range cases {
		got, err := extractOAuthCodeFromInput(tc.input, tc.state)
		if tc.wantErr != "" {
			if err == nil || err.Error() != tc.wantErr {
				t.Errorf("%q: err = %v, want %q", tc.input, err, tc.wantErr)
			}
			continue
		}
		if err != nil || got != tc.want {
			t.Errorf("%q: got %q, %v, want %q", tc.input, got, err, tc.want)
		}
	}
}
