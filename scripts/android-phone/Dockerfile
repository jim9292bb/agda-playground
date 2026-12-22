# Google's Android emulator with a phone (Android 16, Chrome) for checking the
# app with a real on-screen keyboard. See run.sh.
FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl unzip openjdk-21-jre-headless \
      libgl1 libegl1 libpulse0 libnss3 libx11-6 libx11-xcb1 libxcb1 libxcomposite1 libxcursor1 \
      libxdamage1 libxext6 libxfixes3 libxi6 libxrender1 libxtst6 libxkbfile1 libdbus-1-3 \
      libfontconfig1 libasound2t64 libdrm2 libgbm1 libxcb-cursor0 libsm6 libice6 libbsd0 \
  && rm -rf /var/lib/apt/lists/*
ENV ANDROID_HOME=/opt/android ANDROID_SDK_ROOT=/opt/android
ENV PATH=/opt/android/cmdline-tools/latest/bin:/opt/android/platform-tools:/opt/android/emulator:$PATH
RUN mkdir -p /opt/android/cmdline-tools && cd /tmp \
  && curl -fsSLo t.zip https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip \
  && echo "004febf4fc1c08a429c3a8bb9811ce5b48c69652  t.zip" | sha1sum -c \
  && unzip -q t.zip -d /opt/android/cmdline-tools && mv /opt/android/cmdline-tools/cmdline-tools /opt/android/cmdline-tools/latest && rm t.zip
RUN (yes || true) | sdkmanager --licenses >/dev/null \
  && sdkmanager "platform-tools" "emulator" "system-images;android-36;google_apis;x86_64" >/dev/null
# As root: the SDK's programs can be run only by who installed them. run.sh
# drops every capability.
RUN echo no | avdmanager create avd -n phone -k "system-images;android-36;google_apis;x86_64" -d pixel_6 \
  && printf 'hw.keyboard=no\nhw.ramSize=3072\nhw.cpu.ncore=4\ndisk.dataPartition.size=4G\n' >> ~/.android/avd/phone.avd/config.ini
CMD ["emulator", "-avd", "phone", "-no-window", "-no-audio", "-no-boot-anim", "-no-snapshot", "-gpu", "swiftshader_indirect", "-no-metrics"]
