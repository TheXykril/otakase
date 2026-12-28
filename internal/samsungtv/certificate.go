package samsungtv

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"crypto/x509/pkix"
	_ "embed"
	"encoding/asn1"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"slices"
	"strings"
	"time"
)

// authoritiesPEM holds the two Samsung authorities that sign developer
// certificates, as they come with Samsung's own certificate tool. The TV
// wants the matching one beside the certificate.
//
//go:embed authorities.pem
var authoritiesPEM []byte

// account is a signed-in Samsung account, as Samsung's sign-in page hands it
// over.
type account struct {
	AccessToken string `json:"access_token"`
	UserID      string `json:"userId"`
	Email       string `json:"inputEmailID"`
}

var (
	// ErrNoEmail means that the Samsung account has no email address, which
	// the certificate has to name.
	ErrNoEmail = errors.New("the Samsung account has no email address")
	// ErrSignIn means that Samsung no longer knows the sign-in.
	ErrSignIn = errors.New("Samsung did not accept the sign-in")
	// ErrBusy means that Samsung wants a pause between certificates.
	ErrBusy = errors.New("Samsung asks to wait before the next certificate")
)

// parseAccount reads what the sign-in page sent back.
func parseAccount(code string) (account, error) {
	var a account
	if err := json.Unmarshal([]byte(code), &a); err != nil || a.AccessToken == "" || a.UserID == "" {
		return account{}, ErrSignIn
	}
	if a.Email = strings.TrimSpace(a.Email); a.Email == "" {
		return account{}, ErrNoEmail
	}
	return a, nil
}

// maxTVs is how many TVs one certificate names at most.
const maxTVs = 10

// identity is what this device signs apps with: its key, a certificate of
// the author, and one that names the TVs. The key has to stay the same, or a
// TV refuses the next version of the app.
type identity struct {
	Key         []byte `json:"key"`
	Author      []byte `json:"author"`
	Distributor []byte `json:"distributor"`
}

// key returns the private key, made at the first call.
func (id *identity) key() (*rsa.PrivateKey, error) {
	if len(id.Key) > 0 {
		return x509.ParsePKCS1PrivateKey(id.Key)
	}
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		return nil, err
	}
	id.Key = x509.MarshalPKCS1PrivateKey(key)
	return key, nil
}

// lasts reports whether the certificate in der is good for another day.
func lasts(der []byte) bool {
	c, err := x509.ParseCertificate(der)
	return err == nil && time.Until(c.NotAfter) > 24*time.Hour
}

// covers reports whether id can sign an app for the TV called duid.
func (id *identity) covers(duid string) bool {
	return len(id.Key) > 0 && lasts(id.Author) && lasts(id.Distributor) &&
		slices.Contains(certifiedTVs(id.Distributor), duid)
}

// wait is how long until both certificates are valid. Samsung's start a
// moment after they are made.
func (id *identity) wait() time.Duration {
	var wait time.Duration
	for _, der := range [][]byte{id.Author, id.Distributor} {
		if c, err := x509.ParseCertificate(der); err == nil {
			wait = max(wait, time.Until(c.NotBefore))
		}
	}
	return wait
}

// certify gets the certificates for the TV called duid. The author's stays
// while it lasts.
func (p Places) certify(ctx context.Context, id *identity, who account, duid string) error {
	key, err := id.key()
	if err != nil {
		return err
	}
	if !lasts(id.Author) {
		request, err := certificateRequest(key, pkix.RDNSequence{
			field(oidCountry, ""), field(oidProvince, ""), field(oidLocality, ""),
			field(oidOrganization, ""), field(oidUnit, ""), field(oidName, "Otakase"),
		}, nil)
		if err != nil {
			return err
		}
		id.Author, err = p.askCertificate(ctx, "authors", "author.csr", request, who, nil)
		if err != nil {
			return err
		}
	}
	tvs := []string{duid}
	for _, known := range certifiedTVs(id.Distributor) {
		if known != duid && len(tvs) < maxTVs {
			tvs = append(tvs, known)
		}
	}
	names := []string{packagePrefix}
	for _, tv := range tvs {
		names = append(names, devicePrefix+tv)
	}
	request, err := certificateRequest(key, pkix.RDNSequence{
		field(oidName, "TizenSDK"), field(oidUnit, ""), field(oidOrganization, ""),
		field(oidLocality, ""), field(oidProvince, ""), field(oidCountry, ""), field(oidEmail, who.Email),
	}, names)
	if err != nil {
		return err
	}
	distributor, err := p.askCertificate(ctx, "distributors", "distributor.csr", request, who,
		map[string]string{"privilege_level": "public", "developer_type": "Individual"})
	if err != nil {
		return err
	}
	if !slices.Contains(certifiedTVs(distributor), duid) {
		return errors.New("Samsung's certificate does not name the TV")
	}
	id.Distributor = distributor
	return nil
}

const (
	packagePrefix = "URN:tizen:packageid="
	devicePrefix  = "URN:tizen:deviceid="
)

var (
	oidName         = asn1.ObjectIdentifier{2, 5, 4, 3}
	oidCountry      = asn1.ObjectIdentifier{2, 5, 4, 6}
	oidLocality     = asn1.ObjectIdentifier{2, 5, 4, 7}
	oidProvince     = asn1.ObjectIdentifier{2, 5, 4, 8}
	oidOrganization = asn1.ObjectIdentifier{2, 5, 4, 10}
	oidUnit         = asn1.ObjectIdentifier{2, 5, 4, 11}
	oidEmail        = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 9, 1}
	oidAltName      = asn1.ObjectIdentifier{2, 5, 29, 17}
)

// field is one part of a certificate's subject. Samsung's own tool sends the
// ones nobody filled in too, so empty ones stay.
func field(oid asn1.ObjectIdentifier, value string) pkix.RelativeDistinguishedNameSET {
	tag := asn1.TagUTF8String
	switch {
	case oid.Equal(oidEmail):
		tag = asn1.TagIA5String
	case oid.Equal(oidCountry):
		tag = asn1.TagPrintableString
	}
	return pkix.RelativeDistinguishedNameSET{{Type: oid, Value: asn1.RawValue{Tag: tag, Bytes: []byte(value)}}}
}

// certificateRequest asks for a certificate for key, with uris as the names
// it is for.
func certificateRequest(key *rsa.PrivateKey, subject pkix.RDNSequence, uris []string) ([]byte, error) {
	raw, err := asn1.Marshal(subject)
	if err != nil {
		return nil, err
	}
	request := &x509.CertificateRequest{RawSubject: raw, SignatureAlgorithm: x509.SHA256WithRSA}
	if len(uris) > 0 {
		var names []asn1.RawValue
		for _, uri := range uris {
			// 6 is the kind "address". Written by hand, because url.URL
			// would turn URN: into small letters.
			names = append(names, asn1.RawValue{Class: asn1.ClassContextSpecific, Tag: 6, Bytes: []byte(uri)})
		}
		value, err := asn1.Marshal(names)
		if err != nil {
			return nil, err
		}
		request.ExtraExtensions = []pkix.Extension{{Id: oidAltName, Value: value}}
	}
	der, err := x509.CreateCertificateRequest(rand.Reader, request, key)
	if err != nil {
		return nil, err
	}
	return pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE REQUEST", Bytes: der}), nil
}

// certifiedTVs lists the TVs a distributor certificate names.
func certifiedTVs(der []byte) []string {
	c, err := x509.ParseCertificate(der)
	if err != nil {
		return nil
	}
	var tvs []string
	for _, uri := range c.URIs {
		if name := uri.String(); len(name) > len(devicePrefix) && strings.EqualFold(name[:len(devicePrefix)], devicePrefix) {
			tvs = append(tvs, name[len(devicePrefix):])
		}
	}
	return tvs
}

// askCertificate sends a request to Samsung and returns the certificate.
func (p Places) askCertificate(ctx context.Context, kind, name string, request []byte, who account, more map[string]string) ([]byte, error) {
	var body bytes.Buffer
	form := multipart.NewWriter(&body)
	fields := map[string]string{"access_token": who.AccessToken, "user_id": who.UserID, "platform": "VD"}
	for _, set := range []map[string]string{fields, more} {
		for key, value := range set {
			if err := form.WriteField(key, value); err != nil {
				return nil, err
			}
		}
	}
	file, err := form.CreateFormFile("csr", name)
	if err != nil {
		return nil, err
	}
	if _, err := file.Write(request); err != nil {
		return nil, err
	}
	if err := form.Close(); err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, p.Certificates+"/"+kind, &body)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", form.FormDataContentType())
	resp, err := (&http.Client{Timeout: time.Minute}).Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	answer, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return nil, err
	}
	switch {
	case resp.StatusCode == http.StatusUnauthorized:
		return nil, ErrSignIn
	case resp.StatusCode == http.StatusForbidden || resp.StatusCode == http.StatusTooManyRequests:
		return nil, ErrBusy
	case resp.StatusCode != http.StatusOK:
		return nil, fmt.Errorf("Samsung's certificate service answered %s: %s", resp.Status, samsungReason(answer))
	}
	if block, _ := pem.Decode(answer); block != nil {
		answer = block.Bytes
	}
	c, err := x509.ParseCertificate(answer)
	if err != nil {
		return nil, fmt.Errorf("Samsung's certificate cannot be read: %w", err)
	}
	return c.Raw, nil
}

// samsungReason picks the reason out of a refusal.
func samsungReason(answer []byte) string {
	var refusal struct {
		Error struct {
			Description string `json:"description"`
		} `json:"error"`
	}
	json.Unmarshal(answer, &refusal)
	return refusal.Error.Description
}

// authority is the certificate of the one who signed leaf.
func authority(leaf *x509.Certificate) (*x509.Certificate, error) {
	for rest := authoritiesPEM; ; {
		var block *pem.Block
		if block, rest = pem.Decode(rest); block == nil {
			return nil, fmt.Errorf("Samsung signed with an authority this app does not know: %s", leaf.Issuer)
		}
		c, err := x509.ParseCertificate(block.Bytes)
		if err != nil {
			return nil, err
		}
		if leaf.CheckSignatureFrom(c) == nil {
			return c, nil
		}
	}
}
