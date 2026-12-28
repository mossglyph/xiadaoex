# 安装向导语言文件说明

这个目录里的 `ChineseSimplified.isl` 是 Inno Setup 安装向导的简体中文语言文件，它原样取自 Inno Setup 官方源码仓库 jrsoftware/issrc 的 `Files/Languages/ChineseSimplified.isl`，由 Zhenghan Yang 维护，文件头里保留了原作者和出处信息。

Inno Setup 6 的官方发行包没有自带简体中文语言文件，所以把这份文件随仓库一起提供，CI 和本地编译安装包时都直接使用仓库里的这一份，不需要再去网上临时下载，也不会因为下载来源变化而影响发布构建。

以后升级 Inno Setup 大版本时，请顺手核对这份语言文件是否仍然适用，如果官方发行包已经自带简体中文，就可以改用官方自带的那一份并删掉这里的副本。
