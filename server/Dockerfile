# Build: AOT-compiled picpos_cloud on a minimal runtime image.
# The shared packages (path dependencies ../packages/picpos_rules and
# ../packages/picpos_permissions) come in through the named build contexts
# `picpos_rules` and `picpos_permissions`:
#   docker build --build-context picpos_rules=packages/picpos_rules --build-context picpos_permissions=packages/picpos_permissions -t picpos-cloud-test-api server
# or, in docker compose, `additional_contexts: { picpos_rules: ../packages/picpos_rules, picpos_permissions: ../packages/picpos_permissions }`.
FROM dart:stable AS build
WORKDIR /src/server
COPY --from=picpos_rules pubspec.yaml /src/packages/picpos_rules/pubspec.yaml
COPY --from=picpos_rules lib /src/packages/picpos_rules/lib
COPY --from=picpos_permissions pubspec.yaml /src/packages/picpos_permissions/pubspec.yaml
COPY --from=picpos_permissions lib /src/packages/picpos_permissions/lib
COPY pubspec.* ./
RUN dart pub get
COPY . .
RUN mkdir -p /out && dart pub get --offline \
 && dart compile exe bin/server.dart -o /out/server \
 && dart compile exe bin/healthcheck.dart -o /out/healthcheck

FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /out/server /app/server
COPY --from=build /out/healthcheck /app/healthcheck
EXPOSE 8080
ENTRYPOINT ["/app/server"]
