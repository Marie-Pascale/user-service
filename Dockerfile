FROM golang:1.26-alpine

WORKDIR /app

RUN apk add --no-cache gcc=15.2.0-r9 musl-dev=1.2.6-r7 \
    && go install github.com/air-verse/air@v1.65.3 \
    && GOFLAGS="-tags=postgres" go install github.com/golang-migrate/migrate/v4/cmd/migrate@v4.20.1

COPY go.mod go.sum* ./
RUN go mod download

COPY . .

EXPOSE 8080

CMD ["air", "-c", ".air.toml"]
