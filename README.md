# Account Abstraction Project

基于 ERC-4337 和 zkSync 原生账户抽象的智能合约钱包项目。

## 项目概述

本项目实现了两种账户抽象方案：

- **以太坊 ERC-4337**：基于 EntryPoint 的账户抽象实现
- **zkSync Native AA**：基于 zkSync Era 原生账户抽象架构

**核心功能：**

- 在以太坊和 zkSync 上创建可编程的智能合约钱包
- 支持自定义交易验证逻辑
- 实现签名验证和用户操作处理
- 部署并通过抽象账户发送交易

## 开发路线图

1. ✅ 部署能够签署交易的智能合约
2. ✅ 实现 IAccount 接口的 validateUserOp 函数
3. 🔄 添加用户操作验证逻辑，集成 OpenZeppelin 签名验证
4. 🔄 在 zkSync 上创建对应的抽象账户实现

---

## 以太坊 ERC-4337 实现

### 核心接口

账户合约需要实现的核心接口：

```solidity
interface IAccount {
    function validateUserOp(
        PackedUserOperation calldata userOp,
        bytes32 userOpHash,
        uint256 missingAccountFunds
    ) external returns (uint256 validationData);
}
```

### 运行流程

抽象账户（AA）将智能合约作为钱包账户，实现可编程的交易逻辑：

1. 用户创建 UserOperation（用户操作）
2. Bundler 将 UserOperation 发送到 EntryPoint 合约
3. EntryPoint 调用账户合约的 `validateUserOp` 进行验证
4. 验证通过后执行交易

### MinimalAccount Contract

当前的最小账户实现：

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract MinimalAccount {
    // TODO: 实现 IAccount 接口
}
```

### OpenZeppelin 签名验证库

### 1. ECDSA 库 (用于 EOA 签名验证)

**核心签名恢复函数：**

- `recover(bytes32 hash, bytes memory signature)` - 从签名恢复签名者地址
- `recover(bytes32 hash, uint8 v, bytes32 r, bytes32 s)` - 从 v,r,s 参数恢复签名者地址
- `tryRecover()` - 安全版本的恢复函数，返回错误信息

**签名解析函数：**

- `parse(bytes memory signature)` - 将签名解析为 v,r,s 组件
- `parseCalldata(bytes calldata signature)` - calldata 版本的解析函数

### 2. MessageHashUtils 库 (消息哈希处理)

**消息哈希函数：**

- `toEthSignedMessageHash(bytes32 messageHash)` - 生成以太坊签名消息哈希
- `toEthSignedMessageHash(bytes memory message)` - 从原始消息生成签名哈希
- `toDataWithIntendedValidatorHash()` - ERC-191 格式的验证者数据哈希
- `toTypedDataHash(bytes32 domainSeparator, bytes32 structHash)` - EIP-712 类型化数据哈希

### 3. SignatureChecker 库 (智能合约签名验证)

**通用签名验证函数：**

- `isValidSignatureNow(address signer, bytes32 hash, bytes memory signature)` - 验证 EOA 或智能合约签名
- `isValidERC1271SignatureNow()` - 专门用于 ERC-1271 智能合约签名验证
- `areValidSignaturesNow()` - 批量验证多个签名

**支持的签名类型：**

- EOA 签名（通过 ECDSA）
- ERC-1271 智能合约钱包签名
- ERC-7913 扩展签名

### 4. IERC1271 接口

```solidity
interface IERC1271 {
    function isValidSignature(bytes32 hash, bytes calldata signature)
        external view returns (bytes4 magicValue);
}
```

### 使用场景示例

**1. EOA 签名验证：**

```solidity
bytes32 hash = MessageHashUtils.toEthSignedMessageHash(message);
address signer = ECDSA.recover(hash, signature);
```

**2. 智能合约签名验证：**

```solidity
bool isValid = SignatureChecker.isValidSignatureNow(contractAddress, hash, signature);
```

**3. Account Abstraction 中的应用：**

```solidity
// 在 validateUserOp 函数中
bytes32 userOpHash = getUserOperationHash(userOp);
bool isValid = SignatureChecker.isValidSignatureNow(owner, userOpHash, signature);
```

---

## zkSync 原生账户抽象实现

### zkSync vs 以太坊 ERC-4337

| 特性           | 以太坊 ERC-4337      | zkSync Native AA               |
| -------------- | -------------------- | ------------------------------ |
| **架构**       | 基于 EntryPoint 合约 | 原生协议层支持                 |
| **验证函数**   | `validateUserOp`     | `validateTransaction`          |
| **系统合约**   | 不需要               | 需要系统调用                   |
| **nonce 管理** | EntryPoint 管理      | NonceHolder 系统合约           |
| **部署**       | 通过 EntryPoint      | 通过 ContractDeployer 系统合约 |

### System Contracts 深度解析

### 什么是 System Contracts？

zkSync Era 采用**原生账户抽象**架构，与以太坊的 EIP-4337 不同。系统合约（System Contracts）是一组预部署的特殊合约，负责处理核心功能：

| System Contract      | 地址     | 功能           |
| -------------------- | -------- | -------------- |
| **NonceHolder**      | `0x8003` | 管理账户 nonce |
| **ContractDeployer** | `0x8006` | 处理合约部署   |
| **L1Messenger**      | `0x8008` | L1-L2 通信     |
| **SystemContext**    | `0x800b` | 系统上下文信息 |

这些合约有**特殊权限**，可以执行普通合约无法执行的操作（类似操作系统的内核模式）。

### isSystem 标志的作用

在 zkSync 中，每个函数调用都有一个 `isSystem` 布尔标志，控制调用权限：

#### **普通调用 (isSystem = false)**

```solidity
// 示例：转账操作
EfficientCall.rawCall({
    _gas: gas,
    _address: tokenContract,
    _value: 0,
    _data: transferCallData,
    _isSystem: false  // ❌ 普通权限
});
```

**特点：**

- ✅ 正常的权限检查和安全限制
- ❌ **不能调用**系统合约的特权功能
- ✅ 适用于：代币转账、调用普通 DApp 合约

#### **系统调用 (isSystem = true)**

```solidity
// 示例：更新 nonce（必须使用系统调用）
SystemContractsCaller.systemCallWithPropagatedRevert(
    uint32(gasleft()),
    address(NONCE_HOLDER_SYSTEM_CONTRACT),
    0,
    abi.encodeCall(INonceHolder.incrementMinNonceIfEquals, (_transaction.nonce))
    // 隐式 _isSystem: true ✅
);
```

**特点：**

- ✅ **绕过**某些安全检查，拥有特权
- ✅ **允许调用**系统合约的特权功能
- ✅ 适用于：nonce 管理、合约部署、账户验证

### 为什么需要 isSystem 标志？

**核心原因：权限隔离**

```
┌─────────────────────────────────────────────────────┐
│           zkSync 调用权限架构                          │
├─────────────────────────────────────────────────────┤
│                                                     │
│  🔴 普通合约 (isSystem=false)                        │
│     │                                               │
│     ├─ ✅ 可以：调用其他普通合约                       │
│     ├─ ✅ 可以：转账、读取状态                         │
│     └─ ❌ 不可以：调用系统合约特权功能                  │
│                                                     │
│  🟢 账户合约 (可使用 isSystem=true)                  │
│     │                                               │
│     ├─ ✅ validateTransaction: 使用系统调用更新 nonce │
│     ├─ ✅ executeTransaction: 部署合约需要系统调用     │
│     └─ ✅ 可以调用 NonceHolder, ContractDeployer     │
│                                                     │
└─────────────────────────────────────────────────────┘
```

### 实际代码示例：DefaultAccount.sol

zkSync 官方账户实现中的关键代码：

```solidity
// 文件：lib/era-contracts/system-contracts/contracts/DefaultAccount.sol

function _validateTransaction(
    bytes32 _suggestedSignedHash,
    Transaction calldata _transaction
) internal returns (bytes4 magic) {
    // ⚠️ 注意：nonce holder 只能通过 "isSystem" 标志调用
    SystemContractsCaller.systemCallWithPropagatedRevert(
        uint32(gasleft()),
        address(NONCE_HOLDER_SYSTEM_CONTRACT),  // 系统合约地址
        0,
        abi.encodeCall(INonceHolder.incrementMinNonceIfEquals, (_transaction.nonce))
        // 👆 这个调用隐式设置 isSystem = true
    );

    // 如果使用普通调用，会被拒绝：
    // ❌ NONCE_HOLDER.incrementMinNonceIfEquals(nonce);  // 权限不足！

    // ... 签名验证逻辑
}

function _execute(Transaction calldata _transaction) internal {
    address to = address(uint160(_transaction.to));
    bytes calldata data = _transaction.data;

    // 判断是否需要系统调用
    bool isSystemCall;
    if (to == address(DEPLOYER_SYSTEM_CONTRACT) && data.length >= 4) {
        bytes4 selector = bytes4(data[:4]);
        // 部署相关函数需要系统调用权限
        isSystemCall =
            selector == DEPLOYER_SYSTEM_CONTRACT.create.selector ||
            selector == DEPLOYER_SYSTEM_CONTRACT.create2.selector ||
            selector == DEPLOYER_SYSTEM_CONTRACT.createAccount.selector ||
            selector == DEPLOYER_SYSTEM_CONTRACT.create2Account.selector;
    }

    // 根据目标合约类型选择调用模式
    bool success = EfficientCall.rawCall({
        _gas: gas,
        _address: to,
        _value: value,
        _data: data,
        _isSystem: isSystemCall  // 🎯 关键：动态设置权限
    });
}
```

### 模拟调用 vs 系统调用对比

#### 场景 1：普通代币转账

```solidity
// ✅ 使用普通调用 (isSystem = false)
call(address(USDCToken), 0, transferData)
// → 正常执行，不需要特权
```

#### 场景 2：更新账户 nonce

```solidity
// ❌ 普通调用会失败
call(address(NonceHolder), 0, incrementNonceData)
// → 权限不足，调用被拒绝

// ✅ 必须使用系统调用 (isSystem = true)
systemCall(address(NonceHolder), 0, incrementNonceData)
// → 拥有特权，调用成功
```

#### 场景 3：部署新合约

```solidity
// ❌ 普通调用无法部署
call(address(ContractDeployer), 0, createData)
// → 被拒绝

// ✅ 需要系统调用
systemCall(address(ContractDeployer), 0, createData)
// → 成功部署
```

### 为什么叫"绕过模拟"？

zkSync 在执行交易前会进行**模拟执行**（simulation），检查：

- ✅ Gas 是否足够
- ✅ 权限是否正确
- ✅ 调用是否会失败

**模拟调用 (isSystem=false)**：

- 完整的权限检查
- 不能访问系统合约特权功能
- 类似于以太坊的 `eth_call`

**系统调用 (isSystem=true)**：

- **绕过**部分权限检查（因为账户合约被信任）
- 直接执行系统级操作
- 类似于 Linux 的 **syscall**（用户态 → 内核态）

### 安全机制

**谁可以使用 isSystem = true？**

1. ✅ **账户合约**在 `validateTransaction` 和 `executeTransaction` 中
2. ✅ **Bootloader**（zkSync 的交易执行器）
3. ❌ **普通合约**永远不能使用

**系统合约的保护：**

```solidity
// lib/era-contracts/system-contracts/contracts/abstract/SystemContractBase.sol
modifier onlyCallFromSystemContract() {
    if (!SystemContractHelper.isSystemCall() &&
        !SystemContractHelper.isSystemContract(msg.sender)) {
        revert CallerMustBeSystemContract();  // 🛡️ 权限检查
    }
    _;
}
```

### ZkMinimalAccount 中的应用

```solidity
// src/zksync/ZkMinimalAccount.sol
function validateTransaction(
    bytes32 _txHash,
    bytes32 _suggestedSignedHash,
    Transaction memory _transaction
) external payable returns (bytes4 magic) {
    // 📌 这里需要使用系统调用来更新 nonce
    //
    // ❌ 错误做法：
    // nonceHolder.incrementMinNonceIfEquals(_transaction.nonce);
    //
    // ✅ 正确做法：
    // SystemContractsCaller.systemCallWithPropagatedRevert(
    //     uint32(gasleft()),
    //     address(NONCE_HOLDER_SYSTEM_CONTRACT),
    //     0,
    //     abi.encodeCall(INonceHolder.incrementMinNonceIfEquals, (_transaction.nonce))
    // );

    // TODO: 实现完整的验证逻辑
}
```

### 权限对比总结

| 特性           | 普通调用     | 系统调用     |
| -------------- | ------------ | ------------ |
| **isSystem**   | `false`      | `true`       |
| **权限**       | 受限         | 特权         |
| **用途**       | 普通合约交互 | 系统合约操作 |
| **nonce 管理** | ❌ 不允许    | ✅ 允许      |
| **合约部署**   | ❌ 不允许    | ✅ 允许      |
| **使用者**     | 任何合约     | 仅账户合约   |
| **类比**       | 用户态调用   | 内核态调用   |

### ZkMinimalAccount 实现要点

**常见问题：Transaction 类型未定义**

在实现 `ZkMinimalAccount.sol` 时可能遇到编译错误：

```bash
Error (7920): ParserError: Undeclared identifier "Transaction"
```

**解决方案：**

```solidity
// 需要从 TransactionHelper.sol 导入 Transaction 类型
import {TransactionHelper, Transaction} from "...TransactionHelper.sol";
```

**验证函数实现示例：**

参考上文 `ZkMinimalAccount 中的应用` 部分的代码示例。

---

## 编译与测试

### Foundry 配置

由于 zkSync 合约与以太坊 ERC-4337 合约使用不同的编译器，项目采用多 profile 配置：

**foundry.toml：**

```toml
[profile.default]
src = "src"
libs = ["lib"]
remappings = ["@openzeppelin/contracts/=lib/openzeppelin-contracts/contracts/"]

[profile.zksync]
src = "src/zksync"
out = "zkout"
libs = ["lib/era-contracts"]
```

### 编译命令

```bash
# 编译以太坊 ERC-4337 合约
forge build
forge test

# 编译 zkSync 合约
FOUNDRY_PROFILE=zksync forge build --zksync
```

---

## 技术参考

- [ERC-4337: Account Abstraction via Entry Point](https://eips.ethereum.org/EIPS/eip-4337)
- [zkSync Era Native Account Abstraction](https://docs.zksync.io/build/developer-reference/account-abstraction.html)
- [OpenZeppelin Contracts](https://docs.openzeppelin.com/contracts/)
- [ERC-1271: Standard Signature Validation](https://eips.ethereum.org/EIPS/eip-1271)
