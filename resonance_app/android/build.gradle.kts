allprojects {
    repositories {
        // 国内网络优先走镜像；失败再回退官方仓库
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/central") }
        maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
        maven { url = uri("https://mirrors.cloud.tencent.com/nexus/repository/maven-public/") }
        maven { url = uri("https://repo.huaweicloud.com/repository/maven/") }
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// 部分第三方插件（如 audiotags 1.4.5）仍写死 compileSdkVersion 31，而它们依赖的
// AndroidX 组件要求 34+，AGP 9 的 checkReleaseAarMetadata 会让 release 构建失败。
// 这里把插件子工程的 compileSdk 统一抬到与 app 一致的 36（Flutter 3.47 默认值）。
// 用 Groovy 动态调用，避免绑定 AGP 的 DSL 类型（AGP 版本升级不会让脚本编译失败）。
subprojects {
    if (project.name == "app") return@subprojects
    val raiseCompileSdk: (Project) -> Unit = { p ->
        if (p.plugins.hasPlugin("com.android.library")) {
            p.extensions.findByName("android")?.withGroovyBuilder {
                "compileSdkVersion"(36)
            }
        }
    }
    // evaluationDependsOn(":app") 会连带提前评估部分插件子工程；
    // 已评估的直接应用，未评估的挂 afterEvaluate，避免重复注册报错。
    if (project.state.executed) {
        raiseCompileSdk(project)
    } else {
        project.afterEvaluate { raiseCompileSdk(project) }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
