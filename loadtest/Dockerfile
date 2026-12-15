FROM golang:1.27-alpine

RUN apk add --no-cache git

RUN go install github.com/tsenart/vegeta/v12@v12.12.0

ENTRYPOINT ["vegeta"]
