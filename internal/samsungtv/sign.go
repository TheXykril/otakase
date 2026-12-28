package samsungtv

import (
	"archive/zip"
	"bytes"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha512"
	"crypto/x509"
	"encoding/base64"
	"encoding/xml"
	"errors"
	"io"
	"net/url"
	"os"
	"strings"
)

const (
	authorSignature      = "author-signature.xml"
	distributorSignature = "signature1.xml"
)

// digest is a file in the package and its SHA-512.
type digest struct {
	name string
	sum  [sha512.Size]byte
}

// sign writes the package at from to to, signed with id in place of whoever
// signed it before.
func sign(from, to string, id *identity) (err error) {
	key, err := id.key()
	if err != nil {
		return err
	}
	in, err := zip.OpenReader(from)
	if err != nil {
		return err
	}
	defer in.Close()
	var files []*zip.File
	var sums []digest
	for _, f := range in.File {
		if strings.HasSuffix(f.Name, "/") || f.Name == authorSignature || f.Name == distributorSignature {
			continue
		}
		sum, err := sumOf(f)
		if err != nil {
			return err
		}
		files = append(files, f)
		sums = append(sums, digest{f.Name, sum})
	}
	author, err := signature("AuthorSignature", "author", sums, key, id.Author)
	if err != nil {
		return err
	}
	// The TV wants the author's signature first in the distributor's list.
	sums = append([]digest{{authorSignature, sha512.Sum512(author)}}, sums...)
	distributor, err := signature("DistributorSignature", "distributor", sums, key, id.Distributor)
	if err != nil {
		return err
	}

	out, err := os.OpenFile(to, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, out.Close()) }()
	w := zip.NewWriter(out)
	for _, f := range []struct {
		name string
		data []byte
	}{{authorSignature, author}, {distributorSignature, distributor}} {
		entry, err := w.Create(f.name)
		if err != nil {
			return err
		}
		if _, err := entry.Write(f.data); err != nil {
			return err
		}
	}
	for _, f := range files {
		if err := w.Copy(f); err != nil {
			return err
		}
	}
	return w.Close()
}

func sumOf(f *zip.File) (sum [sha512.Size]byte, err error) {
	r, err := f.Open()
	if err != nil {
		return sum, err
	}
	defer r.Close()
	h := sha512.New()
	if _, err := io.Copy(h, r); err != nil {
		return sum, err
	}
	h.Sum(sum[:0])
	return sum, nil
}

const signatureSpace = "http://www.w3.org/2000/09/xmldsig#"

// signature is an XML signature over files. Both parts that get hashed are
// written in their canonical form from the start, so no XML library has to
// bring them there: the namespace stands on the element itself, attributes
// are in order, and no tag closes itself.
func signature(name, role string, files []digest, key *rsa.PrivateKey, certificate []byte) ([]byte, error) {
	leaf, err := x509.ParseCertificate(certificate)
	if err != nil {
		return nil, err
	}
	issuer, err := authority(leaf)
	if err != nil {
		return nil, err
	}

	property := func(id, element, address string) string {
		if address != "" {
			address = ` URI="http://www.w3.org/ns/widgets-digsig#` + address + `"`
		}
		return `<SignatureProperty Id="` + id + `" Target="#` + name + `"><dsp:` + element + address +
			`></dsp:` + element + `></SignatureProperty>`
	}
	properties := ` Id="prop"><SignatureProperties xmlns:dsp="http://www.w3.org/2009/xmldsig-properties">` +
		property("profile", "Profile", "profile") +
		property("role", "Role", "role-"+role) +
		property("identifier", "Identifier", "") +
		`</SignatureProperties></Object>`
	propertiesSum := sha512.Sum512([]byte(`<Object xmlns="` + signatureSpace + `"` + properties))

	const digestMethod = `<DigestMethod Algorithm="http://www.w3.org/2001/04/xmlenc#sha512"></DigestMethod>`
	var info bytes.Buffer
	info.WriteString(`><CanonicalizationMethod Algorithm="http://www.w3.org/2001/10/xml-exc-c14n#"></CanonicalizationMethod>` +
		`<SignatureMethod Algorithm="http://www.w3.org/2001/04/xmldsig-more#rsa-sha512"></SignatureMethod>`)
	for _, f := range files {
		info.WriteString(`<Reference URI="`)
		if err := xml.EscapeText(&info, []byte(reference(f.name))); err != nil {
			return nil, err
		}
		info.WriteString(`">` + digestMethod + `<DigestValue>` + base64.StdEncoding.EncodeToString(f.sum[:]) + `</DigestValue></Reference>`)
	}
	info.WriteString(`<Reference URI="#prop"><Transforms><Transform Algorithm="http://www.w3.org/2006/12/xml-c14n11"></Transform></Transforms>` +
		digestMethod + `<DigestValue>` + base64.StdEncoding.EncodeToString(propertiesSum[:]) + `</DigestValue></Reference></SignedInfo>`)

	signed := sha512.Sum512([]byte(`<SignedInfo xmlns="` + signatureSpace + `"` + info.String()))
	value, err := rsa.SignPKCS1v15(rand.Reader, key, crypto.SHA512, signed[:])
	if err != nil {
		return nil, err
	}

	var out bytes.Buffer
	out.WriteString(`<Signature xmlns="` + signatureSpace + `" Id="` + name + `"><SignedInfo`)
	out.Write(info.Bytes())
	out.WriteString(`<SignatureValue>` + base64.StdEncoding.EncodeToString(value) + `</SignatureValue><KeyInfo><X509Data>`)
	for _, c := range []*x509.Certificate{leaf, issuer} {
		out.WriteString("<X509Certificate>\n" + wrap(base64.StdEncoding.EncodeToString(c.Raw)) + "</X509Certificate>")
	}
	out.WriteString(`</X509Data></KeyInfo><Object` + properties + `</Signature>`)
	return out.Bytes(), nil
}

// reference is a file's name as an address inside the package.
func reference(name string) string {
	parts := strings.Split(name, "/")
	for i, part := range parts {
		parts[i] = url.PathEscape(part)
	}
	return strings.Join(parts, "/")
}

// wrap breaks base64 into the short lines certificates are written in.
func wrap(s string) string {
	var b strings.Builder
	for len(s) > 0 {
		n := min(76, len(s))
		b.WriteString(s[:n] + "\n")
		s = s[n:]
	}
	return b.String()
}
