package adb

import (
	"bytes"
	"context"
	"encoding/binary"
	"fmt"
	"io"
	"strings"
	"time"
)

// syncPiece is how much of a file goes in one DATA packet.
const syncPiece = 64 << 10

// Stream is one service running on the TV.
type Stream struct {
	c             *Conn
	local, remote uint32
	// waiting holds what the TV sent and nobody has read yet.
	waiting bytes.Buffer
	closed  bool
	// quiet is how long the TV may say nothing.
	quiet time.Duration
}

// Open starts a service such as "shell:0 getduid".
func (c *Conn) Open(service string) (*Stream, error) {
	c.next++
	s := &Stream{c: c, local: c.next, quiet: 30 * time.Second}
	if err := c.Send(Frame{CmdOpen, s.local, 0, append([]byte(service), 0)}); err != nil {
		return nil, err
	}
	for s.remote == 0 {
		okay, err := s.next()
		if err != nil {
			return nil, err
		}
		if s.closed {
			return nil, errClosed
		}
		if okay != 0 {
			s.remote = okay
		}
	}
	return s, nil
}

// Answer is the other end of a stream that the frame open asked for. Pretend
// TVs use it.
func (c *Conn) Answer(open Frame) (*Stream, error) {
	c.next++
	s := &Stream{c: c, local: c.next, remote: open.Arg0, quiet: time.Minute}
	return s, c.Send(Frame{CmdOkay, s.local, s.remote, nil})
}

// Quiet sets how long the TV may say nothing.
func (s *Stream) Quiet(d time.Duration) { s.quiet = d }

// Left is what the TV said and nobody has read yet.
func (s *Stream) Left() string { return s.waiting.String() }

// next takes one frame off the line. For the TV's OKAY it returns the TV's
// number for the stream, else 0.
func (s *Stream) next() (okay uint32, err error) {
	s.c.conn.SetReadDeadline(time.Now().Add(s.quiet))
	f, err := s.c.Receive()
	if err != nil {
		return 0, err
	}
	if f.Arg1 != s.local {
		// The end of an earlier stream.
		return 0, nil
	}
	switch f.Command {
	case CmdOkay:
		return f.Arg0, nil
	case CmdWrite:
		s.waiting.Write(f.Data)
		return 0, s.c.Send(Frame{CmdOkay, s.local, f.Arg0, nil})
	case CmdClose:
		s.closed = true
	}
	return 0, nil
}

// Read returns io.EOF once the service has ended.
func (s *Stream) Read(b []byte) (int, error) {
	for s.waiting.Len() == 0 {
		if s.closed {
			return 0, io.EOF
		}
		if _, err := s.next(); err != nil {
			return 0, err
		}
	}
	return s.waiting.Read(b)
}

// Write sends b in pieces the TV takes and waits for its nod after each.
func (s *Stream) Write(b []byte) (int, error) {
	sent := 0
	for sent < len(b) {
		piece := b[sent:min(len(b), sent+s.c.maxData)]
		s.c.conn.SetWriteDeadline(time.Now().Add(30 * time.Second))
		if err := s.c.Send(Frame{CmdWrite, s.local, s.remote, piece}); err != nil {
			return sent, err
		}
		for {
			okay, err := s.next()
			if err != nil {
				return sent, err
			}
			if okay != 0 {
				break
			}
			if s.closed {
				return sent, errClosed
			}
		}
		sent += len(piece)
	}
	return sent, nil
}

// Close ends the stream.
func (s *Stream) Close() error { return s.c.Send(Frame{CmdClose, s.local, s.remote, nil}) }

// Shell runs one of the TV's commands and returns what it printed. line gets
// each line as it comes; nil for none.
func (c *Conn) Shell(ctx context.Context, command string, quiet time.Duration, line func(string)) (string, error) {
	defer context.AfterFunc(ctx, func() { c.conn.Close() })()
	s, err := c.Open("shell:" + command)
	if err != nil {
		return "", err
	}
	defer s.Close()
	s.quiet = quiet
	var all strings.Builder
	told := 0
	piece := make([]byte, 4096)
	for {
		n, err := s.Read(piece)
		all.Write(piece[:n])
		if line != nil {
			text := all.String()
			for {
				end := strings.IndexByte(text[told:], '\n')
				if end < 0 {
					break
				}
				line(strings.TrimSpace(text[told : told+end]))
				told += end + 1
			}
		}
		if err == io.EOF {
			break
		}
		if err != nil {
			return all.String(), err
		}
	}
	if line != nil && told < all.Len() {
		line(strings.TrimSpace(all.String()[told:]))
	}
	return all.String(), nil
}

// Push copies size bytes of file to path on the TV. progress gets the share
// that is there, 0 to 1.
func (c *Conn) Push(ctx context.Context, file io.Reader, size int64, path string, progress func(float64)) error {
	defer context.AfterFunc(ctx, func() { c.conn.Close() })()
	s, err := c.Open("sync:")
	if err != nil {
		return err
	}
	defer s.Close()
	packet := func(id string, data []byte) error {
		b := append([]byte(id), 0, 0, 0, 0)
		binary.LittleEndian.PutUint32(b[4:], uint32(len(data)))
		_, err := s.Write(append(b, data...))
		return err
	}
	if err := packet("SEND", []byte(path)); err != nil {
		return err
	}
	piece := make([]byte, syncPiece)
	var sent int64
	for {
		n, err := io.ReadFull(file, piece)
		if n > 0 {
			if err := packet("DATA", piece[:n]); err != nil {
				return s.refusal(err)
			}
			sent += int64(n)
			progress(float64(sent) / float64(max(size, sent)))
		}
		if err == io.EOF || err == io.ErrUnexpectedEOF {
			break
		}
		if err != nil {
			return err
		}
	}
	if err := packet("DONE", binary.LittleEndian.AppendUint32(nil, uint32(time.Now().Unix()))); err != nil {
		return s.refusal(err)
	}
	return s.verdict()
}

// refusal prefers what the TV said over the broken line that followed.
func (s *Stream) refusal(err error) error {
	if s.waiting.Len() == 0 {
		return err
	}
	if said := s.verdict(); said != nil {
		return said
	}
	return err
}

// verdict reads the TV's answer to a file.
func (s *Stream) verdict() error {
	var head [8]byte
	if _, err := io.ReadFull(s, head[:]); err != nil {
		return err
	}
	why := make([]byte, min(binary.LittleEndian.Uint32(head[4:]), 4096))
	if _, err := io.ReadFull(s, why); err != nil {
		return err
	}
	if string(head[:4]) == "OKAY" {
		return nil
	}
	return fmt.Errorf("the TV did not take the file: %s", why)
}
