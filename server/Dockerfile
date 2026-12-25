FROM debian:stable-slim
RUN useradd --system --create-home --uid 10001 groove && mkdir /data && chown groove /data
COPY bin/groove-server /app/bin/groove-server
COPY groove-server /app/groove-server
ENV GROOVE_DATA=/data PATH=/app:$PATH
USER groove
VOLUME /data
EXPOSE 8799
# Nothing to finish on the way out (bans are saved at once), so stop straight away.
STOPSIGNAL SIGKILL
ENTRYPOINT ["/app/groove-server"]
