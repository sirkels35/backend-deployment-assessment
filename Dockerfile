# Stage 1: Build the application
FROM golang:1.25.1-alpine AS builder

WORKDIR /src

# Copy Go dependency files first
COPY much-to-do/Server/MuchToDo/go.mod ./
COPY much-to-do/Server/MuchToDo/go.sum ./

# Download dependencies
RUN go mod download

# Copy application source
COPY much-to-do/Server/MuchToDo/ ./

# Build the application
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /app/server ./cmd/api

# Stage 2: Create the lean runtime image
FROM alpine:3.22

# Install certificates and wget for HTTPS and health checks
RUN apk add --no-cache ca-certificates wget \
    && addgroup -S app \
    && adduser -S -G app app

WORKDIR /app

# Copy only the compiled application
COPY --from=builder /app/server ./server

# Run as a non-root user
USER app

EXPOSE 8080

# Container health check
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1:8080/health || exit 1

CMD ["./server"]
