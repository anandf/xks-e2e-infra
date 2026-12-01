BIN := bin/xks-e2e

.PHONY: build test fmt vet clean install

build: ## compile the CLI into bin/
	go build -o $(BIN) ./cmd/xks-e2e

test: ## run the unit tests
	go test ./cmd/...

fmt:
	gofmt -l -w cmd/

vet:
	go vet ./cmd/...

install: ## install to $GOBIN (remember to export XKS_REPO_ROOT afterwards)
	go install ./cmd/xks-e2e

clean:
	rm -rf bin/
