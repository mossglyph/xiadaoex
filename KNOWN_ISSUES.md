# 已知问题

## Windows 截图后 Win 键状态残留，单击被误判为 Meta+单击

在 Windows 上使用 Win+Shift+X 或 Win+Shift+S 截图之后，回到应用里普通单击版块或串，会被误判为 Meta+单击，从而在后台打开新标签页，而不是在当前标签页打开。调试日志证实了这一点：每次鼠标按下后向引擎查询按键状态，返回的集合里始终包含 usbHidUsage 为 458979（0x700e3）的左 Win 键，点击判定时 Ctrl 为假而 Meta 为真，于是判定走进了后台打开分支。

根因在 Flutter 引擎一侧。截图界面接管焦点之后，Win 键的松开事件被吞掉，引擎和 `HardwareKeyboard` 的缓存里便残留了左 Win 键一直按着的假状态，而且这个假状态清不掉：窗口失焦时清空应用自己维护的状态没有用，因为每次鼠标按下向引擎查询，引擎又把这个残留的 Win 键查回来；`HardwareKeyboard.syncKeyboardState` 也只往缓存里加键、从不删除残留的键，同样无法清除它。当前使用的 Flutter 版本 3.50.4 仍然存在这个问题。

复现步骤是先打开应用，然后按 Win+Shift+X 截图并等截图界面出现之后再松开 Win 键，最后回到应用里普通单击任意版块或串，此时点击就会被误判为 Meta+单击并在后台打开新标签页。

我们现在的 workaround 是在 Windows 和 Linux 上后台打开只认 Ctrl 键、Win 键不算修饰键，只有 macOS 上才认 Cmd 键。同时，应用自己维护修饰键的按下状态，窗口失活时清空这份状态，鼠标按下时向引擎查询真实按键状态做校准，并且在非 macOS 平台上校准时不取 Meta 键，这样引擎残留的假 Win 键状态就再也进不了点击判定。

上游跟踪方面，我们已经向 Flutter 提交了 issue，地址是 https://github.com/flutter/flutter/issues/199500 ，相关 issue 是 https://github.com/flutter/flutter/issues/141186 。等上游修复这个问题、我们升级 Flutter 并实测截图后单击不再误判之后，就可以移除这套 workaround，恢复直接使用引擎提供的按键状态。
