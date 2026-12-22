export ARCHS = armv7
export TARGET = iphone:clang:10.3:8.0
include $(THEOS)/makefiles/common.mk
APPLICATION_NAME = FrontTube
FrontTube_FILES = main.m Icons.m Browse.m TopicRow.m Shelf.m Tile.m Guide.m Search.m SettingsPage.m Player.m BufferLimit.m Pivot.m EndScreen.m SeekPreview.m Toast.m StatsPanel.m QualityDialog.m BotGuard.m SignIn.m Account.m YTData.m Remote.m Log.m Assets.m AssetZip.c Fetch.m Config.m Signed.m Update.m ConfirmDialog.m LogExport.m LogClean.c \
	YTAuth.m SabrStream.m SabrServer.m \
	Protobuf.m TRMP4Box.m TRMP4FragmentInfo.m TRUmpPart.m TRUmpReader.m TRAdaptiveFormat.m TRSabrMedia.m
FrontTube_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics AVFoundation CoreMedia CoreText CoreImage Security
FrontTube_LIBRARIES = z
FrontTube_CFLAGS = -fobjc-arc '-DLOG_DIR=@"/var/mobile/Library/FrontTube"' '-DREPO_URL=@"$(REPO_URL)"'
FrontTube_LDFLAGS = -undefined dynamic_lookup
# Vendored from TubeReplacer: manual reference counting, so compile these without ARC (per-file flag overrides the
# app's -fobjc-arc, which comes earlier on the command line). The ARC files above call them across the boundary fine.
Protobuf.m_CFLAGS = -fno-objc-arc
TRMP4Box.m_CFLAGS = -fno-objc-arc
TRMP4FragmentInfo.m_CFLAGS = -fno-objc-arc
TRUmpPart.m_CFLAGS = -fno-objc-arc
TRUmpReader.m_CFLAGS = -fno-objc-arc
TRAdaptiveFormat.m_CFLAGS = -fno-objc-arc
TRSabrMedia.m_CFLAGS = -fno-objc-arc
include $(THEOS_MAKE_PATH)/application.mk
