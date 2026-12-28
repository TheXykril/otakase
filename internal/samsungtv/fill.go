package samsungtv

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
)

// fillWays is how many ways fill has to get the address into the window.
const fillWays = 2

// canFill reports whether the phone can fill in Developer Mode's window.
func (s *Setup) canFill() bool {
	return s.remote != nil && s.remote.alive() && s.fills < fillWays
}

// fill switches Developer Mode on, types this phone's address and presses OK.
// The person has said that the window is open: these keys would do something
// else anywhere else. What came of it is read off the TV.
func (s *Setup) fill(ctx context.Context) {
	s.fills++
	s.show(StepFill)
	before, own := s.tv.typed(), s.Status().Own
	if err := s.writeAddress(ctx, before, strings.Split(own, "."), s.fills > 1); err != nil {
		s.log("fill in: " + err.Error())
	}
	for range 4 {
		if !sleep(ctx, windowTime) {
			return
		}
		tv, err := s.places.Read(ctx, s.tv.Address)
		if err != nil || tv.typed() == before {
			continue
		}
		s.log(fmt.Sprintf("filled in, way %d: the TV says %q for %q", s.fills, tv.typed(), own))
		if before == "" && tv.typed() != own && s.remote != nil {
			// Developer Mode just went on, so a note about the restart lies
			// over the page that takes the code.
			s.remote.press(ctx, "KEY_ENTER")
		}
		return
	}
	// The window may be gone, or open and half filled in. The person looks
	// again and goes on.
	s.log(fmt.Sprintf("filled in, way %d: the TV did not take it", s.fills))
	s.fills = fillWays
}

// writeAddress presses the keys for it. The window has On and Off at the top,
// the four boxes below, OK and Cancel at the bottom. Where the focus starts
// and whether a full box passes it on differs, so each row is walked from its
// left end. enter presses OK on a box first, for a TV that takes a number
// only then.
func (s *Setup) writeAddress(ctx context.Context, before string, parts []string, enter bool) error {
	const up, down, left, right, ok = "KEY_UP", "KEY_DOWN", "KEY_LEFT", "KEY_RIGHT", "KEY_ENTER"
	press := func(keys ...string) error {
		if err := s.remote.press(ctx, keys...); err != nil {
			return err
		}
		if !sleep(ctx, keyGap) {
			return ctx.Err()
		}
		return nil
	}
	// OK on a window that has closed would open whatever is behind it.
	open := func() error {
		if tv, err := s.places.Read(ctx, s.tv.Address); err != nil || tv.typed() != before {
			return errors.New("the window closed early")
		}
		return nil
	}

	if err := press(up, up, up, left, ok, up, down, left, left, left); err != nil {
		return err
	}
	for i, part := range parts {
		if err := press(slices.Concat(slices.Repeat([]string{left}, i), slices.Repeat([]string{right}, i))...); err != nil {
			return err
		}
		if enter {
			if err := open(); err != nil {
				return err
			}
			if err := press(ok); err != nil {
				return err
			}
			if !sleep(ctx, windowTime) {
				return ctx.Err()
			}
		}
		if s.remote.keyboard.Load() {
			if err := s.remote.write(part); err != nil {
				return err
			}
			if !sleep(ctx, windowTime) {
				return ctx.Err()
			}
			continue
		}
		var digits []string
		for _, digit := range part {
			digits = append(digits, "KEY_"+string(digit))
		}
		if err := press(digits...); err != nil {
			return err
		}
	}
	if err := press(down, down, left); err != nil {
		return err
	}
	if err := open(); err != nil {
		return err
	}
	return press(ok)
}
