# Upstream release binaries, repackaged; nothing to build from source
%global debug_package %{nil}
%global _build_id_links none
%global __strip /bin/true

Name:           zeron
# renovate: datasource=github-releases depName=zeronsh/zeron extractVersion=^v(?<version>.+)$
Version:        0.3.22
Release:        1%{?dist}
Summary:        Local controller for coding agents

License:        MIT AND OFL-1.1
URL:            https://github.com/zeronsh/zeron
Source0:        %{url}/releases/download/v%{version}/zeron-%{version}-linux-x86_64.tar.gz
Source1:        %{url}/releases/download/v%{version}/zeron-%{version}-linux-aarch64.tar.gz
Source2:        https://raw.githubusercontent.com/zeronsh/zeron/v%{version}/dist/zeron.svg

ExclusiveArch:  x86_64 aarch64

BuildRequires:  desktop-file-utils

# Loaded with dlopen, so not picked up by the automatic dependencies
Requires:       libEGL.so.1()(64bit)
Requires:       libwayland-client.so.0()(64bit)
Requires:       libxkbcommon.so.0()(64bit)

%description
Zeron controls coding agents (Claude Code, Codex, Cursor, OpenCode and others)
locally, with optional multi-device sync. Includes the desktop app and the
background engine. Installed outside ~/.zeron, so the app does not update
itself; updates come with the package.

%prep
%ifarch x86_64
%setup -q -n zeron-%{version}-linux-x86_64
%endif
%ifarch aarch64
%setup -q -T -b 1 -n zeron-%{version}-linux-aarch64
%endif

%build

%install
install -d %{buildroot}%{_libdir}/zeron
cp -a zeron zeron-engine ui plugins-builtin zeron.png %{buildroot}%{_libdir}/zeron/

install -d %{buildroot}%{_bindir}
ln -s ../%{_lib}/zeron/zeron %{buildroot}%{_bindir}/zeron

desktop-file-install --dir=%{buildroot}%{_datadir}/applications zeron.desktop
install -Dpm 0644 %{SOURCE2} %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/zeron.svg

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/zeron.desktop

%files
%license LICENSE THIRD_PARTY_NOTICES.md licenses/
%{_bindir}/zeron
%{_libdir}/zeron/
%{_datadir}/applications/zeron.desktop
%{_datadir}/icons/hicolor/scalable/apps/zeron.svg

%changelog
