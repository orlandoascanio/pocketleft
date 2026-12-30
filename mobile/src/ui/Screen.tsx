import { useState, type ComponentProps } from "react";
import { Animated, Platform, StyleSheet } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import Svg, { Defs, LinearGradient, Rect, Stop } from "react-native-svg";
import { GUTTER, useColors } from "./theme";

const FADE = 14;

/**
 * A tab's scrolling page. Once it scrolls, the top fades to the background so nothing runs into the clock and battery.
 * There is no view around both parts: iOS wouldn't find the scroll view inside one, and the tab bar wouldn't shrink while scrolling.
 */
export function Screen({ top = 16, contentContainerStyle, children, ...rest }: ComponentProps<typeof Animated.ScrollView> & { top?: number }) {
  const c = useColors();
  const insets = useSafeAreaInsets();
  const [y] = useState(() => new Animated.Value(0));
  const [onScroll] = useState(() => Animated.event([{ nativeEvent: { contentOffset: { y } } }], { useNativeDriver: Platform.OS !== "web" }));
  const height = insets.top + FADE;
  return (
    <>
      <Animated.ScrollView
        style={{ flex: 1, backgroundColor: c.bg }}
        scrollEventThrottle={16}
        {...rest}
        onScroll={onScroll}
        contentContainerStyle={[{ paddingTop: insets.top + top, paddingBottom: insets.bottom + 110, paddingHorizontal: GUTTER }, contentContainerStyle]}
      >
        {children}
      </Animated.ScrollView>
      {insets.top > 0 ? (
        <Animated.View
          pointerEvents="none"
          style={[styles.top, { height, opacity: y.interpolate({ inputRange: [0, 16], outputRange: [0, 1], extrapolate: "clamp" }) }]}
        >
          <Svg width="100%" height={height}>
            <Defs>
              <LinearGradient id="screenTop" x1="0" y1="0" x2="0" y2="1">
                <Stop offset="0" stopColor={c.bg} stopOpacity={1} />
                <Stop offset={(insets.top - 6) / height} stopColor={c.bg} stopOpacity={0.96} />
                <Stop offset="1" stopColor={c.bg} stopOpacity={0} />
              </LinearGradient>
            </Defs>
            <Rect width="100%" height={height} fill="url(#screenTop)" />
          </Svg>
        </Animated.View>
      ) : null}
    </>
  );
}

const styles = StyleSheet.create({
  top: { position: "absolute", top: 0, left: 0, right: 0 },
});
