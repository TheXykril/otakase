package samsungtv

import (
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
)

// store is what this device keeps for the next time: what it signs with, and
// the TVs it knows.
type store struct {
	path string

	Identity identity         `json:"identity"`
	TVs      map[string]known `json:"tvs"`
}

// known is a TV that this device has met.
type known struct {
	// Token opens the TV's remote channel without a question.
	Token string `json:"token,omitempty"`
	// DUID is the TV's name in certificates.
	DUID string `json:"duid,omitempty"`
}

func openStore(folder string) (*store, error) {
	s := &store{path: filepath.Join(folder, "samsung-tv.json"), TVs: map[string]known{}}
	saved, err := os.ReadFile(s.path)
	if errors.Is(err, fs.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if json.Unmarshal(saved, s) != nil {
		// Nothing in it is worth more than a TV that can be set up again.
		return &store{path: s.path, TVs: map[string]known{}}, nil
	}
	if s.TVs == nil {
		s.TVs = map[string]known{}
	}
	return s, nil
}

// save replaces the file whole, so that a phone that dies halfway keeps the
// old one.
func (s *store) save() error {
	text, err := json.Marshal(s)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(s.path), 0o700); err != nil {
		return err
	}
	fresh := s.path + ".new"
	if err := os.WriteFile(fresh, text, 0o600); err != nil {
		return err
	}
	return os.Rename(fresh, s.path)
}
