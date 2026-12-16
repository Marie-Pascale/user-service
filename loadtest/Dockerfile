FROM golang:1.26-alpine

RUN apk add --no-cache git=2.56.1-r0 \
    && go install github.com/tsenart/vegeta/v12@v12.12.0

ENTRYPOINT ["vegeta"]
