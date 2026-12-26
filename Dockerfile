# sportello server image (Disco, or any Docker host): docker build .
FROM nimlang/nim:2.2.4 AS build
RUN apt-get update && apt-get install -y --no-install-recommends libpcre3 git && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
RUN sh deps.sh && nimble install -y mummy && sh build.sh

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=build /src/build/sportello /usr/local/bin/sportello
COPY --from=build /src/demo/demo.html /seed/demo.html
ENV SPORTELLO_DATA=/data SPORTELLO_SEED=/seed PORT=8080
EXPOSE 8080
CMD ["sportello"]
