#!/bin/bash
set -e
echo "🚀 Setting up Flutter SDK for Vercel deployment..."
git clone https://github.com/flutter/flutter.git --depth 1 -b stable /tmp/flutter
export PATH="$PATH:/tmp/flutter/bin"
flutter doctor -v
flutter pub get
echo "🔨 Building RoomiePay Flutter Web Release..."
flutter build web --release --dart-define=API_URL=https://roomiepay-backend.onrender.com
echo "✅ Flutter Web build finished in build/web!"

