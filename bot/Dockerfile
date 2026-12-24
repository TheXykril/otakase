# Used by the Home Assistant add-on (config.yaml); runs anywhere Docker does.
FROM golang:1.26-alpine AS build
COPY retry.sh /usr/local/bin/retry
RUN retry apk add --no-cache git
WORKDIR /src
COPY go.mod go.sum ./
RUN retry go mod download
COPY *.go config.yaml CHANGELOG.md ./
COPY assets ./assets
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /otakase-bot .
# Add-on builds use main; branch validation can pin the helper to a branch, a
# tag or a full commit. Fail the build if the matching helper cannot be built.
ARG OTAKASE_HELPER_REF=main
# Only the helper's source, without history. `go install ...@main` downloads
# the whole history in several fetches, and the cleanup git starts in the
# background after one breaks the next: "shallow file has changed since we
# read it".
WORKDIR /helper-src
RUN git init -q && \
    git config maintenance.auto false && \
    git remote add origin https://github.com/TheXykril/otakase && \
    git sparse-checkout set cmd/otakase-helper internal && \
    retry git fetch -q --depth 1 --filter=blob:none origin "$OTAKASE_HELPER_REF" && \
    retry git checkout -q FETCH_HEAD
# Listing the packages downloads the few modules the helper needs.
RUN retry go list -deps ./cmd/otakase-helper > /dev/null
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /helper/ ./cmd/otakase-helper && \
    go version -m /helper/otakase-helper | awk '$1 == "mod" { print $3 }' > /helper-version

FROM alpine:3.22
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=build /otakase-bot /usr/local/bin/otakase-bot
COPY --from=build /helper/ /usr/local/bin/
COPY --from=build /helper-version /usr/local/share/otakase/helper-version
CMD ["otakase-bot"]
